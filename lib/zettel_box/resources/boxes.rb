module ZettelBox
  module Resources
    class Boxes < Base
      def list(skip_cache: false)
        get("/api/v1/boxes", {}, skip_cache: skip_cache)
      end

      def find(slug:, skip_cache: false)
        get("/api/v1/boxes/#{slug}", {}, skip_cache: skip_cache)
      end

      def create(name:, description: nil)
        body = { name: name }
        body[:description] = description if description
        @connection.post("/api/v1/boxes", body)
      end

      def update(slug:, name: nil, description: nil, public: nil)
        body = {}
        body[:name] = name if name
        body[:description] = description if description
        body[:public] = public unless public.nil?
        @connection.patch("/api/v1/boxes/#{slug}", body)
      end

      def delete(slug:)
        @connection.delete("/api/v1/boxes/#{slug}")
      end
    end
  end
end
