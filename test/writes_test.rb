# frozen_string_literal: true

require_relative "test_helper"

class WritesTest < ApiTest
  def test_creation_uses_top_level_fields_and_explicit_defaults
    payload = { title: "New", content: "", metadata: {}, format_version: 1, operation_uid: OPERATION }
    request = stub_json(:post, "/boxes/#{BOX}/zettels", receipt(status: "created", version: 0), body: payload)
    assert_equal receipt(status: "created", version: 0), @client.zettels.create(title: "New", operation_uid: OPERATION)
    assert_requested request, times: 1
  end

  def test_full_save_is_post_with_exact_content_metadata_replacement_and_lease_mapping
    inputs = save_inputs
    metadata = { "nested" => [{ "enabled" => false, "empty" => nil }], "number" => 2.5 }
    inputs[:metadata] = metadata
    request = stub_json(:post, Z, receipt, body: save_body(inputs))
    assert_equal receipt, @client.zettels.update(**inputs)
    assert_equal metadata, inputs[:metadata]
    assert_requested request, times: 1
    assert_not_requested :get, "#{ORIGIN}/api/v1#{Z}"
    assert_not_requested :patch, "#{ORIGIN}/api/v1#{Z}"
    assert_not_requested :post, "#{ORIGIN}/api/v1#{Z}/lease"
  end

  def test_operation_replay_keeps_the_original_inputs_and_receipt_version
    payload = receipt(status: "noop", version: 7)
    payload["result"]["future"] = ["kept"]
    request = stub_json(:post, Z, payload, body: save_body)
    inputs = save_inputs
    2.times { assert_equal payload, @client.zettels.update(**inputs) }
    assert_equal 0, inputs[:expected_lock_version]
    assert_requested request, times: 2
    assert_not_requested :get, /.*/
  end

  def test_conflicts_preserve_every_current_code_without_recovery_requests
    %w[stale_version stale_lease locked operation_conflict archived stale_generation conflict].each do |code|
      request = stub_json(:post, Z, { error: { code: code, message: "Keep your draft and reload." } }, body: save_body, status: 409)
      error = assert_raises(ZettelBox::ConflictError) { @client.zettels.update(**save_inputs) }
      assert_equal 409, error.status
      assert_equal code, error.code
      assert_requested request, times: 1
      WebMock.reset!
    end
  end

  def test_snapshot_restore_and_its_compatibility_alias_require_full_concurrency_inputs
    inputs = save_inputs.reject { |key, _| %i[title content metadata].include?(key) }.merge(snapshot_uid: UUID)
    body = { snapshot_uid: UUID, operation_uid: OPERATION, expected_lock_version: 0, token: LEASE, generation: 1 }
    request = stub_json(:post, "#{Z}/restore", receipt(status: "restored"), body: body)
    assert_equal receipt(status: "restored"), @client.zettels.restore_snapshot(**inputs)
    assert_equal receipt(status: "restored"), @client.zettels.restore(**inputs)
    assert_requested request, times: 2
    assert_raises(ArgumentError) { @client.zettels.restore(slug: SLUG) }
    assert_not_requested :get, %r{/history}
  end

  def test_archive_and_delete_unarchive_use_operation_and_version_but_no_lease
    inputs = { slug: SLUG, expected_lock_version: 4, operation_uid: OPERATION }
    body = inputs.reject { |key, _| key == :slug }
    archived = stub_json(:post, "#{Z}/archive", receipt(version: 5), body: body)
    unarchived = stub_json(:delete, "#{Z}/archive", receipt(version: 6), body: body)
    assert_equal 5, @client.zettels.archive(**inputs).fetch("result").fetch("lock_version")
    assert_equal 6, @client.zettels.unarchive(**inputs).fetch("result").fetch("lock_version")
    assert_requested archived
    assert_requested unarchived
    assert_not_requested :post, %r{/lease}
  end

  def test_title_only_saves_and_missing_complete_authored_state_are_rejected_locally
    assert_raises(ArgumentError) { @client.zettels.update(slug: SLUG, title: "Dangerous") }
    %i[title content metadata operation_uid expected_lock_version lease_token generation].each do |key|
      assert_raises(ArgumentError) { @client.zettels.update(**save_inputs.reject { |name, _| name == key }) }
    end
    assert_raises(ArgumentError) { @client.zettels.create(title: "Missing operation") }
    assert_not_requested :any, /.*/
  end

  def test_write_identity_and_integer_validation_never_coerces
    [nil, "", UUID.upcase.sub("0000", "AAAA"), "not-a-uuid", "../#{UUID}"].each do |value|
      assert_raises(ArgumentError) { @client.zettels.create(title: "New", operation_uid: value) }
      assert_raises(ArgumentError) { @client.zettels.restore_snapshot(**save_inputs.reject { |k, _| %i[title content metadata].include?(k) }, snapshot_uid: value) }
    end
    [-1, "0", 0.0, false, nil].each do |value|
      assert_raises(ArgumentError) { @client.zettels.update(**save_inputs.merge(expected_lock_version: value)) }
      assert_raises(ArgumentError) { @client.zettels.archive(slug: SLUG, operation_uid: OPERATION, expected_lock_version: value) }
    end
    [0, -1, "1", 1.0, nil].each do |value|
      assert_raises(ArgumentError) { @client.zettels.update(**save_inputs.merge(generation: value)) }
    end
    assert_not_requested :any, /.*/
  end

  def test_metadata_is_json_data_with_string_keys_and_replaces_the_whole_object
    [{ tags: [] }, [], { "nested" => { symbol: 1 } }, { "value" => Object.new }, { "x" => Float::NAN },
      { "zettel_box" => {} }, { "_zettel_box" => {} }].each do |metadata|
      assert_raises(ArgumentError) { @client.zettels.update(**save_inputs.merge(metadata: metadata)) }
    end
    request = stub_json(:post, Z, receipt, body: save_body(save_inputs.merge(metadata: {})))
    @client.zettels.update(**save_inputs.merge(metadata: {}))
    assert_requested request
  end

  def test_malformed_receipt_is_a_protocol_error
    [{}, { result: {} }, { result: { status: "saved", snapshot_uid: UUID, lock_version: "1", zettel_slug: SLUG } }].each do |payload|
      stub_json(:post, Z, payload, body: save_body)
      assert_raises(ZettelBox::ProtocolError) { @client.zettels.update(**save_inputs) }
      WebMock.reset!
    end
  end

  def test_old_operations_and_keywords_fail_before_network_access
    [-> { @client.boxes.create(name: "New") }, -> { @client.boxes.update(slug: BOX, name: "New") },
      -> { @client.boxes.delete(slug: BOX) }, -> { @client.zettels.delete(slug: SLUG) },
      -> { @client.search.zettels(q: "test") }, -> { @client.clear_cache! }].each do |call|
      error = assert_raises(ZettelBox::UnsupportedOperationError, &call)
      assert_nil error.status
      refute_empty error.message
    end
    %i[q type public bookmarked sort order limit skip_cache].each do |keyword|
      assert_raises(ArgumentError) { @client.zettels.list(**{ keyword => "old" }) }
    end
    %i[content_markdown yaml_metadata].each do |keyword|
      assert_raises(ArgumentError) { @client.zettels.create(title: "New", operation_uid: OPERATION, **{ keyword => "old" }) }
      assert_raises(ArgumentError) { @client.zettels.update(**save_inputs, **{ keyword => "old" }) }
    end
    %i[cache_store cache_ttl skip_cache].each do |keyword|
      assert_raises(ArgumentError) { client(**{ keyword => "old" }) }
    end
    assert_raises(ArgumentError) { @client.boxes.find(slug: BOX, skip_cache: true) }
    assert_raises(ArgumentError) { @client.zettels.find(slug: SLUG, skip_cache: true) }
    refute_respond_to @client.configuration, :cache_store
    assert_not_requested :any, /.*/
  end
end
