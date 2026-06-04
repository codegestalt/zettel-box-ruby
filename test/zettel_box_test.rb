# frozen_string_literal: true

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)

require "minitest/autorun"
require "webmock/minitest"
require "zettel_box"

WebMock.enable!

class ZettelBoxTest < Minitest::Test
  def setup
    @base_url = "https://app.zettel.box"
    @token = "test-token"
    @box_slug = "bA1b2C3d4E5f6G7h8I9j0K1"

    @client = ZettelBox::Client.new(
      token: @token,
      box_slug: @box_slug,
      base_url: @base_url
    )

    stub_request(:any, /#{Regexp.escape(@base_url)}.*/)
  end

  def test_version
    refute_nil ZettelBox::VERSION
  end

  def test_client_initialization
    client = ZettelBox::Client.new(
      token: "abc",
      box_slug: "xyz",
      base_url: "https://example.com"
    )

    assert_equal "abc", client.configuration.token
    assert_equal "xyz", client.configuration.box_slug
    assert_equal "https://example.com", client.configuration.base_url
  end

  def test_global_configuration
    old_config = ZettelBox::Client.configuration.dup

    ZettelBox::Client.configure do |config|
      config.token = "global-token"
      config.box_slug = "global-box"
    end

    client = ZettelBox::Client.new
    assert_equal "global-token", client.configuration.token
    assert_equal "global-box", client.configuration.box_slug
  ensure
    ZettelBox::Client.configuration = old_config
  end

  def test_boxes_list
    stub_request(:get, "#{@base_url}/api/v1/boxes")
      .to_return(status: 200, body: { boxes: [{ slug: @box_slug, name: "Test Box" }] }.to_json)

    result = @client.boxes.list
    assert_equal [{ "slug" => @box_slug, "name" => "Test Box" }], result["boxes"]
  end

  def test_boxes_find
    stub_request(:get, "#{@base_url}/api/v1/boxes/#{@box_slug}")
      .to_return(status: 200, body: { slug: @box_slug, name: "Test Box", zettel_count: 42 }.to_json)

    result = @client.boxes.find(slug: @box_slug)
    assert_equal @box_slug, result["slug"]
    assert_equal 42, result["zettel_count"]
  end

  def test_zettels_list
    stub_request(:get, "#{@base_url}/api/v1/boxes/#{@box_slug}/zettels")
      .to_return(status: 200, body: { zettels: [{ slug: "z1", title: "Hello" }], meta: { has_more: false } }.to_json)

    result = @client.zettels.list
    assert_equal [{ "slug" => "z1", "title" => "Hello" }], result["zettels"]
  end

  def test_zettels_list_with_filters
    stub_request(:get, "#{@base_url}/api/v1/boxes/#{@box_slug}/zettels?public=true&type=article")
      .to_return(status: 200, body: { zettels: [], meta: {} }.to_json)

    result = @client.zettels.list(type: "article", public: "true")
    assert_equal [], result["zettels"]
  end

  def test_zettels_find
    stub_request(:get, "#{@base_url}/api/v1/boxes/#{@box_slug}/zettels/z1")
      .to_return(status: 200, body: { slug: "z1", title: "Hello", content_markdown: "# Hello" }.to_json)

    result = @client.zettels.find(slug: "z1")
    assert_equal "z1", result["slug"]
    assert_equal "Hello", result["title"]
  end

  def test_zettels_create
    stub_request(:post, "#{@base_url}/api/v1/boxes/#{@box_slug}/zettels")
      .with(body: { zettel: { title: "New Zettel" } }.to_json)
      .to_return(status: 200, body: { slug: "z2", title: "New Zettel" }.to_json)

    result = @client.zettels.create(title: "New Zettel")
    assert_equal "New Zettel", result["title"]
  end

  def test_zettels_update
    stub_request(:patch, "#{@base_url}/api/v1/boxes/#{@box_slug}/zettels/z1")
      .with(body: { zettel: { title: "Updated" } }.to_json)
      .to_return(status: 200, body: { slug: "z1", title: "Updated" }.to_json)

    result = @client.zettels.update(slug: "z1", title: "Updated")
    assert_equal "Updated", result["title"]
  end

  def test_zettels_delete
    stub_request(:delete, "#{@base_url}/api/v1/boxes/#{@box_slug}/zettels/z1")
      .to_return(status: 200, body: {}.to_json)

    result = @client.zettels.delete(slug: "z1")
    assert_equal({}, result)
  end

  def test_zettels_restore
    stub_request(:post, "#{@base_url}/api/v1/boxes/#{@box_slug}/zettels/z1/restore")
      .to_return(status: 200, body: { slug: "z1", title: "Restored" }.to_json)

    result = @client.zettels.restore(slug: "z1")
    assert_equal "Restored", result["title"]
  end

  def test_search_zettels
    stub_request(:get, "#{@base_url}/api/v1/search/zettels?q=hello&limit=5")
      .to_return(status: 200, body: { zettels: [{ slug: "z1", title: "Hello" }] }.to_json)

    result = @client.search.zettels(q: "hello", limit: 5)
    assert_equal [{ "slug" => "z1", "title" => "Hello" }], result["zettels"]
  end

  def test_authentication_error
    stub_request(:get, "#{@base_url}/api/v1/boxes")
      .to_return(status: 401, body: { error: { message: "Invalid token" } }.to_json)

    assert_raises(ZettelBox::AuthenticationError) do
      @client.boxes.list
    end
  end

  def test_not_found_error
    stub_request(:get, "#{@base_url}/api/v1/boxes/unknown")
      .to_return(status: 404, body: { error: { message: "Not found" } }.to_json)

    assert_raises(ZettelBox::NotFoundError) do
      @client.boxes.find(slug: "unknown")
    end
  end

  def test_validation_error
    stub_request(:post, "#{@base_url}/api/v1/boxes/#{@box_slug}/zettels")
      .to_return(status: 422, body: { error: { message: "Validation failed" }, errors: { title: ["can't be blank"] } }.to_json)

    error = assert_raises(ZettelBox::ValidationError) do
      @client.zettels.create(title: "")
    end

    assert_equal "Validation failed", error.message
    assert_equal({ "title" => ["can't be blank"] }, error.errors)
  end

  def test_server_error
    stub_request(:get, "#{@base_url}/api/v1/boxes")
      .to_return(status: 500, body: {}.to_json)

    assert_raises(ZettelBox::ServerError) do
      @client.boxes.list
    end
  end

  def test_read_only_error
    stub_request(:get, "#{@base_url}/api/v1/boxes")
      .to_return(status: 403, body: { error: { code: "read_only", message: "Read-only token" } }.to_json)

    assert_raises(ZettelBox::ReadOnlyError) do
      @client.boxes.list
    end
  end

  def test_permission_error
    stub_request(:get, "#{@base_url}/api/v1/boxes")
      .to_return(status: 403, body: { error: { message: "No access" } }.to_json)

    assert_raises(ZettelBox::PermissionError) do
      @client.boxes.list
    end
  end

  def test_parameter_missing_error
    stub_request(:get, "#{@base_url}/api/v1/search/zettels?q=hello")
      .to_return(status: 422, body: { error: { code: "parameter_missing", message: "Missing parameter" } }.to_json)

    assert_raises(ZettelBox::ParameterMissingError) do
      @client.search.zettels(q: "hello")
    end
  end

  def test_caching_with_store
    fetched_key = nil
    store = Object.new
    store.define_singleton_method(:fetch) do |key, **_options|
      fetched_key = key
      "cached_result"
    end

    client = ZettelBox::Client.new(
      token: @token,
      box_slug: @box_slug,
      base_url: @base_url,
      cache_store: store,
      cache_ttl: 3600
    )

    stub_request(:get, "#{@base_url}/api/v1/boxes")
      .to_return(status: 200, body: { boxes: [] }.to_json)

    result = client.boxes.list
    assert_equal "cached_result", result
    assert_equal "zettel_box_/api/v1/boxes", fetched_key
  end

  def test_skip_cache
    store = Object.new
    store.define_singleton_method(:fetch) do |_key, **_options|
      raise "Should not call fetch when skip_cache is true"
    end

    client = ZettelBox::Client.new(
      token: @token,
      box_slug: @box_slug,
      base_url: @base_url,
      cache_store: store,
      cache_ttl: 3600
    )

    stub_request(:get, "#{@base_url}/api/v1/boxes/#{@box_slug}/zettels")
      .to_return(status: 200, body: { zettels: [] }.to_json)

    result = client.zettels.list(skip_cache: true)
    assert_equal({ "zettels" => [] }, result)
  end

  def test_clear_cache
    deleted_pattern = nil
    store = Object.new
    store.define_singleton_method(:delete_matched) do |pattern|
      deleted_pattern = pattern
    end

    client = ZettelBox::Client.new(
      token: @token,
      box_slug: @box_slug,
      base_url: @base_url,
      cache_store: store,
      cache_ttl: 3600
    )

    client.clear_cache!
    assert_equal "zettel_box_*", deleted_pattern
  end
end
