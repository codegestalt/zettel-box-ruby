module ZettelBox
  module Resources
    class Base
      def initialize(connection, cache, configuration = nil)
        @connection = connection
        @cache = cache
        @configuration = configuration
      end

      private

      def get(path, params = {}, skip_cache: false)
        if skip_cache
          @connection.get(path, params)
        else
          key = cache_key(path, params)
          @cache.fetch(key) { @connection.get(path, params) }
        end
      end

      def cache_key(path, params)
        query = params.reject { |_, v| v.nil? }
                        .sort_by { |k, _| k.to_s }
                        .map { |k, v| "#{k}=#{v}" }
                        .join("&")
        "zettel_box_#{path}#{query.empty? ? "" : "?" + query}"
      end
    end
  end
end
