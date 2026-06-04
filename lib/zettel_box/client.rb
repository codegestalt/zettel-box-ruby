module ZettelBox
  class Client
    attr_reader :configuration

    def initialize(token: nil, box_slug: nil, base_url: nil, cache_store: nil, cache_ttl: nil, timeout: nil, retries: nil)
      @configuration = Configuration.new
      @configuration.token = token || self.class.configuration.token
      @configuration.box_slug = box_slug || self.class.configuration.box_slug
      @configuration.base_url = base_url || self.class.configuration.base_url
      @configuration.cache_store = cache_store || self.class.configuration.cache_store
      @configuration.cache_ttl = cache_ttl || self.class.configuration.cache_ttl
      @configuration.timeout = timeout || self.class.configuration.timeout
      @configuration.retries = retries || self.class.configuration.retries
    end

    def zettels
      @zettels ||= Resources::Zettels.new(connection, cache, configuration)
    end

    def boxes
      @boxes ||= Resources::Boxes.new(connection, cache, configuration)
    end

    def search
      @search ||= Resources::Search.new(connection, cache, configuration)
    end

    def clear_cache!
      cache.delete_matched("zettel_box_*")
    end

    class << self
      attr_writer :configuration

      def configuration
        @configuration ||= Configuration.new
      end

      def configure
        yield(configuration)
      end
    end

    private

    def connection
      @connection ||= Connection.new(configuration)
    end

    def cache
      @cache ||= Cache.new(configuration.cache_store, configuration.cache_ttl)
    end
  end
end
