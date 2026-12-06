# frozen_string_literal: true

require_relative "test_helper"

class LeasesTest < ApiTest
  def test_acquire_renew_release_and_forced_release_keep_their_distinct_shapes
    acquired = { "result" => { "token" => LEASE, "generation" => 1, "expires_at" => 1_234_567_890.5 } }
    renewed = { "result" => { "generation" => 1, "expires_at" => 1_234_568_000.0 } }
    released = { "result" => { "generation" => 2 } }
    forced = { "result" => { "generation" => 3 } }
    stub_json(:post, "#{Z}/lease", acquired, body: {})
    stub_json(:post, "#{Z}/lease/renew", renewed, body: { token: LEASE, generation: 1 })
    stub_json(:post, "#{Z}/lease/release", released, body: { token: LEASE, generation: 1 })
    stub_json(:post, "#{Z}/lease/force-release", forced, body: { reason: "Recover abandoned editor" })
    assert_equal acquired, @client.zettels.acquire_lease(slug: SLUG)
    assert_equal renewed, @client.zettels.renew_lease(slug: SLUG, lease_token: LEASE, generation: 1)
    assert_equal released, @client.zettels.release_lease(slug: SLUG, lease_token: LEASE, generation: 1)
    assert_equal forced, @client.zettels.force_release_lease(slug: SLUG, reason: "Recover abandoned editor")
    refute_includes @client.inspect, LEASE
    refute_includes @client.zettels.inspect, LEASE
  end

  def test_lease_conflicts_do_not_force_release_or_renew_automatically
    target = client(retries: 3)
    request = stub_json(:post, "#{Z}/lease", { error: { code: "locked", message: "Keep your draft." } }, body: {}, status: 409)
    error = assert_raises(ZettelBox::ConflictError) { target.zettels.acquire_lease(slug: SLUG) }
    assert_equal "locked", error.code
    assert_requested request, times: 1
    assert_not_requested :post, "#{ORIGIN}/api/v1#{Z}/lease/force-release"
    assert_not_requested :post, "#{ORIGIN}/api/v1#{Z}/lease/renew"
  end

  def test_lease_input_validation_and_response_validation
    ["", "  ", nil, "x" * 1_001].each do |value|
      assert_raises(ArgumentError) { @client.zettels.force_release_lease(slug: SLUG, reason: value) }
    end
    [0, "1", 1.0].each do |value|
      assert_raises(ArgumentError) { @client.zettels.renew_lease(slug: SLUG, lease_token: LEASE, generation: value) }
    end
    assert_not_requested :any, /.*/
    [{ result: { generation: 1 } }, { result: { token: LEASE, generation: "1", expires_at: 1_000 } }].each do |payload|
      stub_json(:post, "#{Z}/lease", payload, body: {})
      assert_raises(ZettelBox::ProtocolError) { @client.zettels.acquire_lease(slug: SLUG) }
      WebMock.reset!
    end
  end
end
