# frozen_string_literal: true

require_relative "test_helper"

class TransportTest < ApiTest
  def test_all_http_statuses_expose_the_actual_status_and_code
    mappings = { 400 => ZettelBox::BadRequestError, 401 => ZettelBox::AuthenticationError,
      403 => ZettelBox::PermissionError, 404 => ZettelBox::NotFoundError, 409 => ZettelBox::ConflictError,
      410 => ZettelBox::AuthorizationExpiredError, 413 => ZettelBox::PayloadTooLargeError,
      422 => ZettelBox::ValidationError, 429 => ZettelBox::RateLimitError,
      500 => ZettelBox::ServerError, 502 => ZettelBox::ServerError, 503 => ZettelBox::ServerError,
      504 => ZettelBox::ServerError, 418 => ZettelBox::Error }
    mappings.each do |status, klass|
      stub_json(:get, "/boxes", { error: { code: "server_code", message: "Safe message." } }, status: status, headers: { "Retry-After" => "2" })
      error = assert_raises(klass) { @client.boxes.list }
      assert_equal klass, error.class
      assert_kind_of ZettelBox::Error, error
      assert_equal status, error.status
      assert_equal "server_code", error.code
      assert_equal "Safe message.", error.message
      assert_equal "2", error.retry_after
      assert_nil error.details
      WebMock.reset!
    end
  end

  def test_validation_details_are_preserved_without_an_invented_errors_hash
    [nil, ["bad checksum"], { "file" => "mismatch" }].each do |details|
      problem = { code: "integrity", message: "File verification failed." }
      problem[:details] = details unless details.nil?
      stub_json(:get, "/boxes", { error: problem }, status: 422)
      error = assert_raises(ZettelBox::ValidationError) { @client.boxes.list }
      assert_equal details, error.details unless details.nil?
      assert_nil error.details if details.nil?
      WebMock.reset!
    end
  end

  def test_malformed_non_json_and_empty_errors_do_not_hide_http_status_or_echo_html
    ["", "<html>private proxy diagnostic</html>", "not json", "[]", "null", "false", '{"error":[]}', '{"error":{"message":42,"code":null}}'].each do |body|
      request = stub_request(:get, "#{ORIGIN}/api/v1/boxes").to_return(status: 429, body: body)
      error = assert_raises(ZettelBox::RateLimitError) { @client.boxes.list }
      assert_equal 429, error.status
      assert_nil error.code
      refute_includes error.message, "private proxy"
      assert_requested request, times: 1
      WebMock.reset!
    end
  end

  def test_redirects_are_never_followed_and_do_not_forward_credentials
    [301, 302, 303, 307, 308].each do |status|
      ["#{ORIGIN}/login", "https://other.example.test/api/v1/boxes"].each do |location|
        request = stub_json(:get, "/boxes", {}, status: status, headers: { "Location" => location })
        error = assert_raises(ZettelBox::RedirectError) { @client.boxes.list }
        assert_equal status, error.status
        assert_includes error.message, "exact Node URL"
        assert_requested request, times: 1
        assert_not_requested :any, %r{https://other.example.test/}
        assert_not_requested :get, "#{ORIGIN}/login"
        WebMock.reset!
      end
    end
  end

  def test_invalid_success_json_and_html_are_protocol_errors_without_retries
    target = client(retries: 3)
    invalid_utf8 = '{"boxes":[{"slug":"bExample","name":"'.b + "\xff".b + '","available":true}],"next_after":null}'.b
    ["", "<html>Login</html>", "broken", "[]", "null", "42", "{}", invalid_utf8].each do |body|
      request = stub_request(:get, "#{ORIGIN}/api/v1/boxes").to_return(status: 200, body: body)
      error = assert_raises(ZettelBox::ProtocolError) { target.boxes.list }
      assert_nil error.status
      assert_nil error.cause
      assert_requested request, times: 1
      WebMock.reset!
    end
  end

  def test_network_timeout_dns_and_tls_errors_are_safe_transport_errors
    [Timeout::Error.new("#{TOKEN} timeout"), SocketError.new("#{TOKEN} DNS"),
      Errno::ECONNRESET.new(TOKEN), OpenSSL::SSL::SSLError.new("#{TOKEN} certificate")].each do |failure|
      request = stub_request(:get, "#{ORIGIN}/api/v1/boxes").to_raise(failure)
      error = assert_raises(ZettelBox::TransportError) { @client.boxes.list }
      assert_nil error.status
      assert_nil error.cause
      refute_includes error.full_message, TOKEN
      assert_requested request, times: 1
      WebMock.reset!
    end
  end

  def test_configured_get_attempt_bound_includes_transport_failures
    target = client(retries: 2)
    request = stub_request(:get, "#{ORIGIN}/api/v1/boxes").to_timeout
    delays = without_delay(target) do
      assert_raises(ZettelBox::TransportError) { target.boxes.list }
    end
    assert_equal [0.25, 0.5], delays
    assert_requested request, times: 3
  end

  def test_transient_get_http_retries_succeed_within_the_bound
    [429, 502, 503, 504].each do |status|
      target = client(retries: 2)
      request = stub_json(:get, "/boxes", {}, status: status, headers: { "Retry-After" => "0" })
        .then.to_return(status: status, body: "", headers: { "Retry-After" => "1" })
        .then.to_return(status: 200, body: JSON.generate(fixture("boxes")))
      delays = without_delay(target) { assert_equal fixture("boxes"), target.boxes.list }
      assert_equal [0.0, 1.0], delays
      assert_requested request, times: 3
      WebMock.reset!
    end
  end

  def test_valid_http_date_retry_after_and_bounded_wait
    target = client(retries: 2)
    now = Time.utc(2026, 12, 6, 12, 0, 0)
    header = (now + 3).httpdate
    request = stub_json(:get, "/boxes", {}, status: 503, headers: { "Retry-After" => header })
      .then.to_return(status: 200, body: JSON.generate(fixture("boxes")))
    Time.stub(:now, now) do
      assert_equal [3.0], without_delay(target) { target.boxes.list }
    end
    assert_requested request, times: 2
    WebMock.reset!
    request = stub_json(:get, "/boxes", {}, status: 429, headers: { "Retry-After" => "3600" })
    delays = without_delay(target) { assert_raises(ZettelBox::RateLimitError) { target.boxes.list } }
    assert_empty delays
    assert_requested request, times: 1
  end

  def test_invalid_retry_after_uses_backoff_and_exhaustion_preserves_http_status
    target = client(retries: 1)
    request = stub_json(:get, "/boxes", {}, status: 503, headers: { "Retry-After" => "tomorrow" })
    delays = without_delay(target) do
      error = assert_raises(ZettelBox::ServerError) { target.boxes.list }
      assert_equal 503, error.status
      assert_equal "tomorrow", error.retry_after
    end
    assert_equal [0.25], delays
    assert_requested request, times: 2
  end

  def test_non_transient_statuses_and_tls_failures_are_not_retried
    target = client(retries: 2)
    [400, 401, 403, 404, 409, 410, 413, 422, 500, 501].each do |status|
      request = stub_json(:get, "/boxes", {}, status: status)
      without_delay(target) { assert_raises(ZettelBox::Error) { target.boxes.list } }
      assert_requested request, times: 1
      WebMock.reset!
    end
    request = stub_request(:get, "#{ORIGIN}/api/v1/boxes").to_raise(OpenSSL::SSL::SSLError)
    without_delay(target) { assert_raises(ZettelBox::TransportError) { target.boxes.list } }
    assert_requested request, times: 1
    WebMock.reset!
    request = stub_request(:get, "#{ORIGIN}/api/v1/boxes").to_raise(Errno::EACCES)
    without_delay(target) do
      error = assert_raises(ZettelBox::TransportError) { target.boxes.list }
      refute error.retryable?
    end
    assert_requested request, times: 1
  end

  def test_writes_delete_and_lease_acquisition_are_attempted_once
    target = client(retries: 5)
    [429, 502, 503, 504].each do |status|
      request = stub_json(:post, Z, {}, body: save_body, status: status)
      assert_raises(ZettelBox::Error) { target.zettels.update(**save_inputs) }
      assert_requested request, times: 1
      WebMock.reset!
    end
    request = stub_json(:delete, "#{Z}/archive", {}, body: { operation_uid: OPERATION, expected_lock_version: 0 }, status: 503)
    assert_raises(ZettelBox::ServerError) { target.zettels.unarchive(slug: SLUG, operation_uid: OPERATION, expected_lock_version: 0) }
    assert_requested request, times: 1
    request = stub_request(:post, "#{ORIGIN}/api/v1#{Z}/lease").to_timeout
    assert_raises(ZettelBox::TransportError) { target.zettels.acquire_lease(slug: SLUG) }
    assert_requested request, times: 1
  end

  def test_uncertain_save_is_not_retried_but_caller_can_replay_the_identical_inputs
    target = client(retries: 4)
    request = stub_request(:post, "#{ORIGIN}/api/v1#{Z}")
      .with(body: JSON.parse(JSON.generate(save_body)),
        headers: { "Authorization" => "Bearer #{TOKEN}", "Accept" => "application/json", "Content-Type" => "application/json" })
      .to_timeout.then.to_return(status: 200, body: JSON.generate(receipt))
    inputs = save_inputs
    assert_raises(ZettelBox::TransportError) { target.zettels.update(**inputs) }
    assert_requested request, times: 1
    assert_equal receipt, target.zettels.update(**inputs)
    assert_requested request, times: 2
    assert_equal 0, inputs.fetch(:expected_lock_version)
    assert_equal OPERATION, inputs.fetch(:operation_uid)
    assert_not_requested :get, /.*/
  end

  def test_underlying_http_disables_implicit_retries_and_verifies_tls
    original = Net::HTTP.method(:new)
    sessions = []
    factory = lambda do |*args|
      assert_nil args[2], "environment proxies must not change the configured route"
      original.call(*args).tap { |http| sessions << http }
    end
    stub_json(:get, "/boxes", fixture("boxes"))
    Net::HTTP.stub(:new, factory) { @client.boxes.list }
    assert_equal 1, sessions.length
    session = sessions.first
    assert_equal 0, session.max_retries
    assert_equal OpenSSL::SSL::VERIFY_PEER, session.verify_mode
    assert session.use_ssl?
    assert_equal [30, 30, 30], [session.open_timeout, session.read_timeout, session.write_timeout]
  end

  def test_exception_messages_and_inspection_do_not_echo_api_or_proof_key_secrets
    inputs = save_inputs
    stub_json(:post, Z, { error: { code: "stale_lease", message: "bad #{TOKEN} #{LEASE}" } }, body: save_body, status: 409)
    error = assert_raises(ZettelBox::ConflictError) { @client.zettels.update(**inputs) }
    [TOKEN, LEASE].each { |secret| refute_includes error.full_message + error.inspect, secret }
    verifier = "v" * 43
    stub_json(:post, "/auth/cli_sessions/#{UUID}/exchange", { error: "bad #{verifier}" }, body: { verifier: verifier }, status: 410, authenticated: false)
    error = assert_raises(ZettelBox::AuthorizationExpiredError) { @client.authorizations.exchange(id: UUID, verifier: verifier) }
    refute_includes error.full_message + @client.inspect, verifier
  end
end
