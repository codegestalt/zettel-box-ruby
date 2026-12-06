# frozen_string_literal: true

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "minitest/autorun"
require "webmock/minitest"
require "stringio"
require "digest"
require "zettel_box"

WebMock.disable_net_connect!

# WebMock intercepts before Net::HTTP serializes #set_form. Exercise the HTTP
# library's actual wire encoder against an in-memory socket, so strict stubs can
# check multipart headers/bytes without constructing a second multipart format.
module MultipartWireCapture
  class Socket < StringIO
    def continue_timeout
      nil
    end
  end

  def request(outgoing, *args, &block)
    if outgoing.content_type == "multipart/form-data" && outgoing.body.nil?
      wire = Socket.new("".b)
      outgoing.exec(wire, "1.1", outgoing.path)
      outgoing.body = wire.string.split("\r\n\r\n", 2).last
    end
    super
  end
end
Net::HTTP.prepend(MultipartWireCapture)

class ApiTest < Minitest::Test
  ORIGIN = "https://node.example.test:4443"
  TOKEN = "zb_api_#{'a' * 43}"
  OTHER_TOKEN = "zb_api_#{'b' * 43}"
  BOX = "bExample"
  SLUG = "zExample"
  UUID = "00000000-0000-0000-0000-000000000001"
  OPERATION = "00000000-0000-0000-0000-000000000002"
  LEASE = "lease-secret-#{'c' * 43}"
  Z = "/boxes/#{BOX}/zettels/#{SLUG}"

  def setup
    super
    WebMock.reset!
    @old_configuration = ZettelBox::Client.configuration
    ZettelBox::Client.configuration = ZettelBox::Configuration.new
    @client = client
  end

  def teardown
    ZettelBox::Client.configuration = @old_configuration
    WebMock.reset!
    super
  end

  def client(**options)
    ZettelBox::Client.new(**{ base_url: ORIGIN, token: TOKEN, box_slug: BOX }.merge(options))
  end

  def fixture(key)
    JSON.parse(File.read(File.join(__dir__, "fixtures/current_api.json"))).fetch(key)
  end

  def receipt(status: "saved", version: 1)
    { "result" => { "status" => status, "snapshot_uid" => UUID, "lock_version" => version, "zettel_slug" => SLUG } }
  end

  def rows(count, start: 1)
    Array.new(count) do |i|
      { "slug" => format("z%04d", i + start), "title" => "Note #{i + start}", "snapshot_uid" => UUID, "lock_version" => 0 }
    end
  end

  def save_inputs
    { slug: SLUG, title: "Draft", content: "# Exact\r\n<script>raw()</script>\n", metadata: { "tags" => ["new"] },
      operation_uid: OPERATION, expected_lock_version: 0, lease_token: LEASE, generation: 1 }
  end

  def save_body(inputs = save_inputs)
    inputs.reject { |key, _| %i[slug box_slug lease_token].include?(key) }.merge(token: inputs.fetch(:lease_token), format_version: 1)
  end

  def stub_json(method, path, response, body: nil, status: 200, authenticated: true, origin: ORIGIN, token: TOKEN, headers: {})
    expected_headers = { "Accept" => "application/json", "Content-Type" => "application/json" }
    expected_headers["Authorization"] = "Bearer #{token}" if authenticated
    stub_request(method, "#{origin}/api/v1#{path}")
      .with(headers: expected_headers) do |request|
        auth_ok = authenticated || !request.headers.key?("Authorization")
        body_ok = body.nil? ? (request.body.nil? || request.body.empty?) : JSON.parse(request.body) == JSON.parse(JSON.generate(body))
        auth_ok && body_ok
      end
      .to_return(status: status, body: JSON.generate(response), headers: { "Content-Type" => "application/json" }.merge(headers))
  end

  def without_delay(target = @client)
    delays = []
    target.instance_variable_get(:@connection).stub(:sleep, ->(delay) { delays << delay }) { yield delays }
    delays
  end
end
