# frozen_string_literal: true

require_relative "test_helper"

class SubscribersTest < ApiTest
  PATH = "/boxes/#{BOX}/subscribers"
  EMAIL = "person@example.test"
  ACCEPTED = { "result" => { "accepted" => true } }.freeze

  def test_resource_is_memoized_and_requires_no_credentials_or_requests_until_create
    target = client(token: nil, box_slug: nil)
    assert_instance_of ZettelBox::Resources::Subscribers, target.subscribers
    assert_same target.subscribers, target.subscribers
    assert_not_requested :any, /.*/
  end

  def test_create_sends_only_the_unchanged_email_in_one_authenticated_post
    email = "  Person@Example.TEST \t"
    request = stub_json(:post, PATH, ACCEPTED, body: { email: email })
    assert_equal ACCEPTED, @client.subscribers.create(email: email)
    assert_equal "  Person@Example.TEST \t", email
    assert_requested request, times: 1
    assert_not_requested :get, /.*/
    assert_not_requested :post, %r{/lease}
  end

  def test_box_override_works_with_or_without_a_default
    [@client, client(box_slug: nil)].each do |target|
      request = stub_json(:post, "/boxes/bOther/subscribers", ACCEPTED, body: { email: EMAIL })
      assert_equal ACCEPTED, target.subscribers.create(email: EMAIL, box_slug: "bOther")
      assert_requested request, times: 1
      WebMock.reset!
    end
    assert_equal BOX, @client.configuration.box_slug
  end

  def test_missing_or_invalid_box_fails_before_network_access
    assert_raises(ArgumentError) { client(box_slug: nil).subscribers.create(email: EMAIL) }
    ["", " ", "../other", "bOther/subscribers", "bOther?x=1", false, 1, [], "b" * 129, "\xff"].each do |slug|
      assert_raises(ArgumentError) { @client.subscribers.create(email: EMAIL, box_slug: slug) }
      assert_raises(ArgumentError) { client(box_slug: slug).subscribers.create(email: EMAIL) }
    end
    assert_not_requested :any, /.*/
  end

  def test_missing_credentials_fail_before_network_access
    assert_raises(ZettelBox::ConfigurationError) { client(token: nil).subscribers.create(email: EMAIL) }
    assert_not_requested :any, /.*/
  end

  def test_invalid_email_types_blank_strings_and_encoding_fail_locally
    [nil, false, 12, :email, [EMAIL], { email: EMAIL }, "", " \t\r\n", "\xff", "person\0@example.test"].each do |email|
      assert_raises(ArgumentError) { @client.subscribers.create(email: email) }
    end
    assert_not_requested :any, /.*/
  end

  def test_missing_email_and_unknown_keywords_fail_locally
    assert_raises(ArgumentError) { @client.subscribers.create }
    %i[name confirmed purpose operation_uid lease_token expected_lock_version].each do |keyword|
      assert_raises(ArgumentError) { @client.subscribers.create(email: EMAIL, **{ keyword => "unsupported" }) }
    end
    %i[list find update delete subscribe unsubscribe payment].each { |method| refute_respond_to @client.subscribers, method }
    assert_not_requested :any, /.*/
  end

  def test_email_syntax_and_length_are_left_to_the_server
    ["invalid-email", "x" * 1025].each do |email|
      request = stub_json(:post, PATH, { error: { code: "invalid_request", message: "Enter a valid email address." } },
        body: { email: email }, status: 400)
      error = assert_raises(ZettelBox::BadRequestError) { @client.subscribers.create(email: email) }
      assert_equal "invalid_request", error.code
      assert_requested request, times: 1
      WebMock.reset!
    end
  end

  def test_accepted_envelope_preserves_unknown_fields
    payload = { "result" => { "accepted" => true, "future" => [1, nil] }, "extra" => { "value" => false } }
    stub_json(:post, PATH, payload, body: { email: EMAIL })
    assert_equal payload, @client.subscribers.create(email: EMAIL)
    assert_same payload, ZettelBox::Protocol.validate(:subscriber_signup, payload)
  end

  def test_malformed_envelopes_are_protocol_errors
    [nil, [], true, "accepted", {}, { result: nil }, { result: [] }, { result: "accepted" },
      { result: {} }, { result: { accepted: false } }, { result: { accepted: nil } },
      { result: { accepted: "true" } }, { result: { accepted: 1 } }, receipt].each do |payload|
      request = stub_json(:post, PATH, payload, body: { email: EMAIL })
      assert_raises(ZettelBox::ProtocolError) { @client.subscribers.create(email: EMAIL) }
      assert_requested request, times: 1
      WebMock.reset!
    end
  end

  def test_signup_does_not_relax_the_zettel_receipt_contract
    stub_json(:post, "/boxes/#{BOX}/zettels", ACCEPTED,
      body: { title: "New", content: "", metadata: {}, format_version: 1, operation_uid: OPERATION })
    assert_raises(ZettelBox::ProtocolError) { @client.zettels.create(title: "New", operation_uid: OPERATION) }
  end

  def test_malformed_json_is_not_retried
    target = client(retries: 2)
    request = stub_request(:post, "#{ORIGIN}/api/v1#{PATH}")
      .with(body: JSON.generate(email: EMAIL), headers: { "Authorization" => "Bearer #{TOKEN}" })
      .to_return(status: 200, body: '{"result":')
    assert_raises(ZettelBox::ProtocolError) { target.subscribers.create(email: EMAIL) }
    assert_requested request, times: 1
  end

  def test_deliberate_repeated_calls_make_two_posts
    request = stub_json(:post, PATH, ACCEPTED, body: { email: EMAIL })
    2.times { assert_equal ACCEPTED, @client.subscribers.create(email: EMAIL) }
    assert_requested request, times: 2
    assert_not_requested :get, /.*/
  end

  def test_timeout_is_not_retried
    target = client(retries: 2)
    request = stub_request(:post, "#{ORIGIN}/api/v1#{PATH}")
      .with(body: JSON.generate(email: EMAIL), headers: { "Authorization" => "Bearer #{TOKEN}" })
      .to_timeout
    without_delay(target) do |delays|
      error = assert_raises(ZettelBox::TransportError) { target.subscribers.create(email: EMAIL) }
      assert_nil error.status
      assert_empty delays
    end
    assert_requested request, times: 1
  end

  def test_typed_http_errors_propagate_without_retries_and_keep_optional_retry_after
    target = client(retries: 2)
    [[400, "invalid_request", ZettelBox::BadRequestError], [401, "unauthorized", ZettelBox::AuthenticationError],
      [404, "not_found", ZettelBox::NotFoundError], [429, "rate_limited", ZettelBox::RateLimitError],
      [503, "unavailable", ZettelBox::ServerError]].each do |status, code, klass|
      [nil, "2"].each do |retry_after|
        headers = retry_after ? { "Retry-After" => retry_after } : {}
        request = stub_json(:post, PATH, { error: { code: code, message: "Request failed." } },
          body: { email: EMAIL }, status: status, headers: headers)
        without_delay(target) do |delays|
          error = assert_raises(klass) { target.subscribers.create(email: EMAIL) }
          assert_equal status, error.status
          assert_equal code, error.code
          retry_after ? assert_equal(retry_after, error.retry_after) : assert_nil(error.retry_after)
          assert_empty delays
        end
        assert_requested request, times: 1
        WebMock.reset!
      end
    end
  end

  def test_redirect_is_not_followed
    request = stub_json(:post, PATH, {}, body: { email: EMAIL }, status: 302, headers: { "Location" => "#{ORIGIN}/login" })
    error = assert_raises(ZettelBox::RedirectError) { @client.subscribers.create(email: EMAIL) }
    assert_equal 302, error.status
    assert_requested request, times: 1
    assert_not_requested :get, /.*/
  end
end
