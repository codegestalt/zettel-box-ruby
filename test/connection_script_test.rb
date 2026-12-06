# frozen_string_literal: true

require_relative "test_helper"

class ConnectionScriptTest < ApiTest
  def run_script
    values = { "ZETTEL_BOX_BASE_URL" => ORIGIN, "ZETTEL_BOX_API_TOKEN" => TOKEN, "ZETTEL_BOX_BOX_SLUG" => BOX }
    ENV.stub(:fetch, ->(key) { values.fetch(key) }) do
      load File.expand_path("../bin/test_connection", __dir__)
    end
  end

  def test_connection_check_uses_current_reads_and_limits_only_local_display
    stub_json(:get, "/boxes/#{BOX}", fixture("box"))
    stub_json(:get, "/boxes/#{BOX}/zettels", { zettels: rows(30), next_after: "z0030" })
    document = fixture("zettel")
    document["zettel"]["slug"] = "z0001"
    stub_json(:get, "/boxes/#{BOX}/zettels/z0001", document)
    output, errors = capture_io { run_script }
    assert_empty errors
    assert_includes output, "Required read checks passed."
    assert_includes output, "z0003: Note 3"
    refute_includes output, "Note 4"
    refute_includes output, TOKEN
    assert_not_requested :get, "#{ORIGIN}/api/v1/boxes/#{BOX}/zettels?after=z0030"
    assert_not_requested :get, "#{ORIGIN}/api/v1/me/identity"
  end

  def test_required_read_failure_exits_unsuccessfully_without_claiming_success
    stub_json(:get, "/boxes/#{BOX}", fixture("box"))
    stub_json(:get, "/boxes/#{BOX}/zettels", {}, status: 401)
    output, errors = capture_io do
      failure = assert_raises(SystemExit) { run_script }
      assert_equal 1, failure.status
    end
    refute_includes output, "checks passed"
    assert_includes errors, "HTTP 401"
    refute_includes output + errors, TOKEN
  end
end
