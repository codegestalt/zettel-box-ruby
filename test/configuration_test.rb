# frozen_string_literal: true

require_relative "test_helper"

class ConfigurationTest < ApiTest
  def test_version_and_package_name
    assert_equal "0.2.0", ZettelBox::VERSION
    assert_equal "zettel-box-ruby", Gem::Specification.load(File.expand_path("../zettel_box.gemspec", __dir__)).name
  end

  def test_normalizes_both_url_forms_without_duplicate_prefix
    ["", "/", "/api/v1", "/api/v1/"].each do |suffix|
      target = client(base_url: ORIGIN + suffix)
      request = stub_json(:get, "/boxes", fixture("boxes"))
      assert_equal ORIGIN, target.configuration.base_url
      assert_equal fixture("boxes"), target.boxes.list
      assert_requested request, times: 1
      WebMock.reset!
    end
  end

  def test_local_http_hosts_and_explicit_remote_https
    %w[localhost 127.0.0.1 zettel-box.localhost].each do |host|
      origin = "http://#{host}:3418"
      stub_json(:get, "/boxes", fixture("boxes"), origin: origin)
      assert_equal fixture("boxes"), client(base_url: "#{origin}/api/v1/").boxes.list
    end
    assert_equal "https://remote.example.test", client(base_url: "https://remote.example.test:443/").configuration.base_url
  end

  def test_rejects_missing_or_unsafe_node_urls_without_echoing_them
    [nil, "", "http://remote.example.test", "ftp://localhost", "//localhost", "https://user:secret@node.test",
      "https://node.test/?token=secret", "https://node.test/#secret", "https://node.test/other", "https://node.test/api/v1//",
      "https://node.test/../api/v1", "https://node.test:0", "https://node.test:65536", "https://node.test\\@elsewhere.test",
      "https://node.test\nInjected:secret", "https://node.test/\xff".dup.force_encoding("UTF-8")].each do |value|
      error = assert_raises(ZettelBox::ConfigurationError) { client(base_url: value) }
      assert_nil error.status
      refute_includes error.message, "secret"
    end
    assert_raises(ZettelBox::ConfigurationError) { ZettelBox::Client.new }
    assert_not_requested :any, /.*/
  end

  def test_configuration_snapshot_is_isolated_and_explicit_nil_overrides_a_default
    origin, token, box = ORIGIN.dup, TOKEN.dup, BOX.dup
    ZettelBox::Client.configure do |config|
      config.base_url, config.token, config.box_slug = origin, token, box
      config.timeout, config.retries = 10, 2
    end
    captured = ZettelBox::Client.new
    override = ZettelBox::Client.new(token: nil, box_slug: nil, retries: 0, timeout: 7)
    origin.replace("https://other.example.test")
    token.replace(OTHER_TOKEN)
    box.replace("bOther")
    ZettelBox::Client.configure { |config| config.timeout = 99 }
    assert_equal [ORIGIN, TOKEN, BOX, 10, 2], ZettelBox::Configuration::ATTRIBUTES.map { |key| captured.configuration.public_send(key) }
    assert_nil override.configuration.token
    assert_nil override.configuration.box_slug
    assert_equal 0, override.configuration.retries
    assert_equal 7, override.configuration.timeout
    assert captured.configuration.frozen?
    request = stub_json(:get, "/boxes", fixture("boxes"))
    captured.boxes.list
    assert_requested request
    assert_not_requested :any, %r{https://other.example.test/}
  end

  def test_missing_token_and_box_fail_locally_without_identity_probing
    target = client(token: nil, box_slug: nil)
    assert_raises(ZettelBox::ConfigurationError) { target.boxes.list }
    assert_raises(ArgumentError) { target.zettels.list }
    assert_raises(ArgumentError) { target.attachments.download(slug: SLUG, attachment_uid: UUID) }
    assert_not_requested :any, /.*/
    stub_json(:get, "/boxes/#{BOX}", fixture("box"))
    assert_equal fixture("box"), @client.boxes.find(slug: BOX)
    assert_not_requested :get, "#{ORIGIN}/api/v1/me/identity"
  end

  def test_rejects_header_injection_and_invalid_transport_options
    ["", " ", "abc\r\nX-Evil: yes", "abc\0", "abc def"].each do |value|
      error = assert_raises(ZettelBox::ConfigurationError) { client(token: value) }
      refute_includes error.message, value unless value.empty? || value == " "
    end
    [-1, "2", 1.5, nil].each { |value| assert_raises(ZettelBox::ConfigurationError) { client(retries: value) } }
    [0, -1, "30", Float::INFINITY, Float::NAN, Complex(1, 1), nil].each { |value| assert_raises(ZettelBox::ConfigurationError) { client(timeout: value) } }
    assert_not_requested :any, /.*/
  end

  def test_inspection_redacts_credentials_for_clients_configuration_and_resources
    [@client, @client.configuration, @client.zettels, @client.boxes, @client.attachments, @client.authorizations,
      @client.instance_variable_get(:@connection), ZettelBox::Client.configuration].each do |object|
      refute_includes object.inspect, TOKEN
    end
  end

  def test_route_identifiers_and_cursors_reject_injection
    ["../other", "z/other", "z%2Fother", "z?q=secret", "https://other.test", "z#fragment", "z\n", "_z", "z" * 129, [], 1].each do |value|
      assert_raises(ArgumentError) { @client.zettels.find(slug: value) }
      assert_raises(ArgumentError) { @client.zettels.list(box_slug: value) }
      assert_raises(ArgumentError) { @client.boxes.find(slug: value) }
      assert_raises(ArgumentError) { @client.boxes.list(after: value) }
      assert_raises(ArgumentError) { @client.zettels.list(after: value) }
    end
    assert_not_requested :any, /.*/
  end
end
