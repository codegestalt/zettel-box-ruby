# frozen_string_literal: true

require_relative "test_helper"
require "base64"

class AuthorizationsTest < ApiTest
  VERIFIER = "v" * 43
  CHALLENGE = Base64.urlsafe_encode64(Digest::SHA256.digest(VERIFIER), padding: false)

  def test_start_sends_boolean_and_challenge_without_bearer_even_when_configured
    [true, false].each do |read_only|
      result = { "id" => UUID, "expires_at" => "2026-12-06T12:05:00Z" }
      request = stub_json(:post, "/auth/cli_sessions", result,
        body: { device_name: "Ruby script", challenge: CHALLENGE, read_only: read_only }, authenticated: false)
      assert_equal result, @client.authorizations.start(device_name: "Ruby script", challenge: CHALLENGE, read_only: read_only)
      assert_requested request
      WebMock.reset!
    end
  end

  def test_default_scope_is_read_only_and_tokenless_client_works
    target = client(token: nil)
    result = { "id" => UUID, "expires_at" => "2026-12-06T12:05:00Z" }
    stub_json(:post, "/auth/cli_sessions", result, body: { device_name: "Reader", challenge: CHALLENGE, read_only: true }, authenticated: false)
    assert_equal result, target.authorizations.start(device_name: "Reader", challenge: CHALLENGE)
  end

  def test_status_states_use_one_get_and_never_poll_implicitly
    %w[pending granted denied consumed].each do |state|
      request = stub_json(:get, "/auth/cli_sessions/#{UUID}", { status: state }, authenticated: false)
      assert_equal({ "status" => state }, @client.authorizations.status(id: UUID))
      assert_requested request, times: 1
      WebMock.reset!
    end
  end

  def test_exchange_is_one_time_and_does_not_mutate_the_clients_credential
    result = { "token" => OTHER_TOKEN, "read_only" => false }
    request = stub_json(:post, "/auth/cli_sessions/#{UUID}/exchange", result, body: { verifier: VERIFIER }, authenticated: false)
    assert_equal result, @client.authorizations.exchange(id: UUID, verifier: VERIFIER)
    assert_equal TOKEN, @client.configuration.token
    assert_requested request, times: 1
  end

  def test_exchange_is_not_retried_after_an_uncertain_response
    target = client(token: nil, retries: 4)
    request = stub_request(:post, "#{ORIGIN}/api/v1/auth/cli_sessions/#{UUID}/exchange")
      .with(body: JSON.generate(verifier: VERIFIER), headers: { "Accept" => "application/json", "Content-Type" => "application/json" }) { |req| !req.headers.key?("Authorization") }
      .to_timeout
    error = assert_raises(ZettelBox::TransportError) { target.authorizations.exchange(id: UUID, verifier: VERIFIER) }
    refute_includes error.full_message, VERIFIER
    assert_nil target.configuration.token
    assert_requested request, times: 1
  end

  def test_string_error_body_preserves_http_status_without_json_type_errors
    stub_json(:get, "/auth/cli_sessions/#{UUID}", { error: "Authorization expired or unavailable. Start again." }, status: 410, authenticated: false)
    error = assert_raises(ZettelBox::AuthorizationExpiredError) { @client.authorizations.status(id: UUID) }
    assert_equal 410, error.status
    assert_nil error.code
    assert_equal "Authorization expired or unavailable. Start again.", error.message
  end

  def test_proof_keys_scope_and_ids_are_strict_and_redacted
    ["true", "false", nil, 1].each do |value|
      assert_raises(ArgumentError) { @client.authorizations.start(device_name: "CLI", challenge: CHALLENGE, read_only: value) }
    end
    ["secret", "v" * 44, "v" * 42 + "!", nil].each do |value|
      error = assert_raises(ArgumentError) { @client.authorizations.exchange(id: UUID, verifier: value) }
      refute_includes error.message, "secret"
      assert_raises(ArgumentError) { @client.authorizations.start(device_name: "CLI", challenge: value) }
    end
    assert_raises(ArgumentError) { @client.authorizations.status(id: "../other") }
    assert_not_requested :any, /.*/
  end

  def test_malformed_authorization_success_is_not_accepted
    stub_json(:post, "/auth/cli_sessions", { id: UUID, expires_at: 123 }, body: { device_name: "CLI", challenge: CHALLENGE, read_only: true }, authenticated: false)
    assert_raises(ZettelBox::ProtocolError) { @client.authorizations.start(device_name: "CLI", challenge: CHALLENGE) }
    stub_json(:get, "/auth/cli_sessions/#{UUID}", { status: "unknown" }, authenticated: false)
    assert_raises(ZettelBox::ProtocolError) { @client.authorizations.status(id: UUID) }
    stub_json(:post, "/auth/cli_sessions/#{UUID}/exchange", { token: OTHER_TOKEN, read_only: "false" }, body: { verifier: VERIFIER }, authenticated: false)
    assert_raises(ZettelBox::ProtocolError) { @client.authorizations.exchange(id: UUID, verifier: VERIFIER) }
  end
end
