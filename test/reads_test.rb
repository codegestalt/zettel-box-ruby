# frozen_string_literal: true

require_relative "test_helper"

class ReadsTest < ApiTest
  def test_wrapped_details_unavailable_boxes_and_unknown_fields_are_preserved
    %w[box zettel].each do |kind|
      payload = fixture(kind)
      payload["additional"] = { "future" => true }
      payload[kind]["additional"] = 42
      path = kind == "box" ? "/boxes/#{BOX}" : Z
      stub_json(:get, path, payload)
      result = kind == "box" ? @client.boxes.find(slug: BOX) : @client.zettels.find(slug: SLUG)
      assert_equal payload, result
      assert result.keys.all? { |key| key.is_a?(String) }
    end
    stub_json(:get, "/boxes", fixture("boxes"))
    assert_equal({ "slug" => "bOffline", "name" => nil, "available" => false }, @client.boxes.list.fetch("boxes").last)
    refute fixture("box").fetch("box").key?("zettel_count")
  end

  def test_identity_is_explicit_and_identity_scope_denial_does_not_disable_content
    stub_json(:get, "/me/identity", fixture("identity"))
    assert_equal fixture("identity"), @client.identity
    WebMock.reset!
    stub_json(:get, "/me/identity", { error: { code: "identity_scope", message: "Remote identity requires a user-scoped credential." } }, status: 403)
    error = assert_raises(ZettelBox::PermissionError) { @client.identity }
    assert_equal "identity_scope", error.code
    stub_json(:get, Z, fixture("zettel"))
    assert_equal fixture("zettel"), @client.zettels.find(slug: SLUG)
  end

  def test_single_page_cursors_and_per_call_box_overrides
    next_cursor = "bNext_1-2"
    stub_json(:get, "/boxes?after=bBefore", { boxes: [], next_after: next_cursor })
    assert_equal next_cursor, @client.boxes.list(after: "bBefore").fetch("next_after")
    stub_json(:get, "/boxes/bOther/zettels?after=zBefore_1-2", { zettels: [], next_after: "zNext" })
    assert_equal "zNext", @client.zettels.list(box_slug: "bOther", after: "zBefore_1-2").fetch("next_after")
    assert_requested :get, "#{ORIGIN}/api/v1/boxes", times: 1, query: { after: "bBefore" }
    assert_not_requested :get, "#{ORIGIN}/api/v1/boxes?after=#{next_cursor}"
  end

  def test_zettel_enumerator_is_lazy_and_traverses_more_than_thirty_rows
    first, second = rows(30), rows(5, start: 31)
    cursor = first.last.fetch("slug")
    stub_json(:get, "/boxes/#{BOX}/zettels", { zettels: first, next_after: cursor })
    stub_json(:get, "/boxes/#{BOX}/zettels?after=#{cursor}", { zettels: second, next_after: nil })
    enum = @client.zettels.each
    assert_kind_of Enumerator::Lazy, enum
    assert_not_requested :any, /.*/
    assert_equal first.first(3), enum.take(3).to_a
    assert_not_requested :get, "#{ORIGIN}/api/v1/boxes/#{BOX}/zettels?after=#{cursor}"
    assert_equal first + second, @client.zettels.each.to_a
    yielded = []
    @client.zettels.each { |row| yielded << row }
    assert_equal first + second, yielded
  end

  def test_box_traversal_continues_through_an_empty_intermediate_page
    first = { "slug" => "b01", "name" => "First", "available" => true }
    last = { "slug" => "b61", "name" => nil, "available" => false }
    stub_json(:get, "/boxes", { boxes: [first], next_after: "b30" })
    stub_json(:get, "/boxes?after=b30", { boxes: [], next_after: "b60" })
    stub_json(:get, "/boxes?after=b60", { boxes: [last], next_after: nil })
    assert_kind_of Enumerator::Lazy, @client.boxes.each
    assert_equal [first, last], @client.boxes.each.to_a
  end

  def test_zettel_traversal_continues_through_an_empty_page
    stub_json(:get, "/boxes/#{BOX}/zettels", { zettels: [], next_after: "z030" })
    stub_json(:get, "/boxes/#{BOX}/zettels?after=z030", { zettels: rows(1, start: 31), next_after: nil })
    assert_equal rows(1, start: 31), @client.zettels.each.to_a
  end

  def test_bad_repeated_and_backwards_cursors_are_protocol_errors
    ["https://other.test/page", "../bNext", 42, false, "", "zPrevious", "zStart"].each do |cursor|
      stub_json(:get, "/boxes/#{BOX}/zettels?after=zStart", { zettels: [], next_after: cursor })
      assert_raises(ZettelBox::ProtocolError) { @client.zettels.list(after: "zStart") }
      WebMock.reset!
    end
    stub_json(:get, "/boxes", { boxes: [], next_after: "b1" })
    stub_json(:get, "/boxes?after=b1", { boxes: [], next_after: "b1" })
    assert_raises(ZettelBox::ProtocolError) { @client.boxes.each.to_a }
    assert_not_requested :any, %r{https://other.test/}
  end

  def test_later_page_errors_do_not_repeat_yielded_rows_or_restart_traversal
    first = rows(2)
    initial = stub_json(:get, "/boxes/#{BOX}/zettels", { zettels: first, next_after: "z0002" })
    later = stub_json(:get, "/boxes/#{BOX}/zettels?after=z0002", { error: { code: "not_found", message: "Resource not found." } }, status: 404)
    enum = @client.zettels.each
    assert_equal first[0], enum.next
    assert_equal first[1], enum.next
    error = assert_raises(ZettelBox::NotFoundError) { enum.next }
    assert_equal 404, error.status
    assert_requested initial, times: 1
    assert_requested later, times: 1
  end

  def test_page_budget_terminates_an_advancing_but_unbounded_server
    stub_request(:get, %r{#{Regexp.escape(ORIGIN)}/api/v1/boxes(?:\?after=b[0-9]+)?\z})
      .with(headers: { "Authorization" => "Bearer #{TOKEN}", "Accept" => "application/json", "Content-Type" => "application/json" })
      .to_return do |request|
        after = URI.decode_www_form(URI(request.uri).query.to_s).to_h.fetch("after", "b0").delete_prefix("b").to_i
        { body: JSON.generate(boxes: [], next_after: format("b%04d", after + 1)) }
      end
    error = assert_raises(ZettelBox::ProtocolError) { @client.boxes.each.to_a }
    assert_includes error.message, "1000 page budget"
    assert_requested :get, %r{#{Regexp.escape(ORIGIN)}/api/v1/boxes}, times: 1_000
  end

  def test_later_page_get_retries_are_bounded_without_restarting_the_collection
    target = client(retries: 1)
    first = stub_json(:get, "/boxes/#{BOX}/zettels", { zettels: rows(1), next_after: "z0001" })
    later = stub_json(:get, "/boxes/#{BOX}/zettels?after=z0001", {}, status: 503)
    enum = target.zettels.each
    assert_equal rows(1).first, enum.next
    without_delay(target) { assert_raises(ZettelBox::ServerError) { enum.next } }
    assert_requested first, times: 1
    assert_requested later, times: 2
  end

  def test_item_budget_is_enforced_before_yielding_an_excessive_page
    excessive = Array.new(100_001) { { slug: "b1", name: "Example", available: true } }
    stub_json(:get, "/boxes", { boxes: excessive, next_after: nil })
    assert_raises(ZettelBox::ProtocolError) { @client.boxes.each.next }
  end

  def test_required_envelopes_and_field_types_are_validated
    cases = [
      ["/boxes", { boxes: [] }, -> { @client.boxes.list }],
      ["/boxes", { boxes: ["bad"], next_after: nil }, -> { @client.boxes.list }],
      ["/boxes", { boxes: [{ slug: BOX, name: nil, available: true }], next_after: nil }, -> { @client.boxes.list }],
      ["/boxes/#{BOX}", { slug: BOX, name: "Old" }, -> { @client.boxes.find(slug: BOX) }],
      [Z, { zettel: { slug: SLUG, content_markdown: "Old" } }, -> { @client.zettels.find(slug: SLUG) }],
      [Z, fixture("zettel").tap { |p| p["zettel"]["metadata"] = [] }, -> { @client.zettels.find(slug: SLUG) }],
      [Z, fixture("zettel").tap { |p| p["zettel"]["lock_version"] = "0" }, -> { @client.zettels.find(slug: SLUG) }],
      ["/me/identity", fixture("identity").tap { |p| p["credential"]["read_only"] = "true" }, -> { @client.identity }]
    ]
    cases.each do |path, payload, call|
      stub_json(:get, path, payload)
      assert_raises(ZettelBox::ProtocolError, &call)
      WebMock.reset!
    end
  end

  def test_authenticated_reads_are_not_cached_after_denial
    [401, 404].each do |status|
      request = stub_json(:get, Z, fixture("zettel"))
        .then.to_return(status: status, body: "")
      assert_equal fixture("zettel"), @client.zettels.find(slug: SLUG)
      error = assert_raises(status == 401 ? ZettelBox::AuthenticationError : ZettelBox::NotFoundError) { @client.zettels.find(slug: SLUG) }
      assert_equal status, error.status
      assert_requested request, times: 2
      WebMock.reset!
    end
  end

  def test_origins_and_credentials_never_share_response_state
    other = client(base_url: "https://other.example.test", token: OTHER_TOKEN)
    stub_json(:get, "/boxes", fixture("boxes"))
    stub_json(:get, "/boxes", { boxes: [], next_after: nil }, origin: "https://other.example.test", token: OTHER_TOKEN)
    assert_equal fixture("boxes"), @client.boxes.list
    assert_empty other.boxes.list.fetch("boxes")
  end
end
