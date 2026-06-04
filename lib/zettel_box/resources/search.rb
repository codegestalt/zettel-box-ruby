module ZettelBox
  module Resources
    class Search < Base
      def zettels(q:, limit: nil)
        params = { q: q }
        params[:limit] = limit if limit
        @connection.get("/api/v1/search/zettels", params)
      end
    end
  end
end
