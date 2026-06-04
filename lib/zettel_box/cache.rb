module ZettelBox
  class Cache
    def initialize(store = nil, ttl = 3600)
      @store = store
      @ttl = ttl
    end

    def fetch(key, &block)
      if @store
        @store.fetch(key, expires_in: @ttl, &block)
      else
        yield
      end
    end

    def delete_matched(pattern)
      @store&.delete_matched(pattern)
    end
  end
end
