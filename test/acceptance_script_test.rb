# frozen_string_literal: true

require_relative "test_helper"
require_relative "../script/server_contract"
require "open3"
require "rbconfig"

class AcceptanceScriptTest < ApiTest
  def test_pre_subscribers_revision_is_refused_before_any_connection
    output, status = run_worker("ZETTEL_BOX_SERVER_REVISION" => "ca5191af58093bd0a30b4278702b1be3ceddd26d")
    refute status.success?
    assert_includes output, "Server revision differs"
  end

  def test_same_head_without_reviewed_subscribers_sources_is_refused
    output, status = run_worker("ZETTEL_BOX_SERVER_CONTRACT_SHA256" => "0" * 64)
    refute status.success?
    assert_includes output, "Server source fingerprint differs"
  end

  private

  def run_worker(overrides)
    env = { "ZETTEL_BOX_DISPOSABLE_TEST" => "1", "ZETTEL_BOX_SERVER_REVISION" => ServerContract::REVISION,
      "ZETTEL_BOX_SERVER_CONTRACT_SHA256" => ServerContract::SHA256, "ZETTEL_BOX_BASE_URL" => nil,
      "ZETTEL_BOX_API_TOKEN" => nil, "ZETTEL_BOX_READ_ONLY_API_TOKEN" => nil, "ZETTEL_BOX_SUBSCRIBER_TOKEN" => nil }
    Open3.capture2e(env.merge(overrides), RbConfig.ruby, File.expand_path("../script/verify_current_api.rb", __dir__), "--worker")
  end
end
