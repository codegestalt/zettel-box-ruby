module ZettelBox
  class Configuration
    attr_accessor :base_url, :token, :box_slug, :timeout, :retries, :cache_store, :cache_ttl

    def initialize
      @base_url = "https://app.zettel.box/api/v1"
      @timeout = 30
      @retries = 3
      @cache_ttl = 3600 # 1 hour
    end
  end
end
