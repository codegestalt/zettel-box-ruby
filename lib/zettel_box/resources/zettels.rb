module ZettelBox
  module Resources
    class Zettels < Base
      def list(box_slug: configuration_box_slug, q: nil, type: nil, public: nil, bookmarked: nil, sort: nil, order: nil, limit: nil, after: nil, skip_cache: false)
        params = {}
        params[:q] = q if q
        params[:type] = type if type
        params[:public] = public if public
        params[:bookmarked] = bookmarked if bookmarked
        params[:sort] = sort if sort
        params[:order] = order if order
        params[:limit] = limit if limit
        params[:after] = after if after

        get("/api/v1/boxes/#{box_slug}/zettels", params, skip_cache: skip_cache)
      end

      def find(box_slug: configuration_box_slug, slug:, skip_cache: false)
        get("/api/v1/boxes/#{box_slug}/zettels/#{slug}", {}, skip_cache: skip_cache)
      end

      def create(box_slug: configuration_box_slug, title:, content: nil, content_markdown: nil, yaml_metadata: nil)
        body = { zettel: { title: title } }
        body[:zettel][:content] = content if content
        body[:zettel][:content_markdown] = content_markdown if content_markdown
        body[:zettel][:yaml_metadata] = yaml_metadata if yaml_metadata

        @connection.post("/api/v1/boxes/#{box_slug}/zettels", body)
      end

      def update(box_slug: configuration_box_slug, slug:, title: nil, content: nil, content_markdown: nil, yaml_metadata: nil)
        body = { zettel: {} }
        body[:zettel][:title] = title if title
        body[:zettel][:content] = content if content
        body[:zettel][:content_markdown] = content_markdown if content_markdown
        body[:zettel][:yaml_metadata] = yaml_metadata if yaml_metadata

        @connection.patch("/api/v1/boxes/#{box_slug}/zettels/#{slug}", body)
      end

      def delete(box_slug: configuration_box_slug, slug:)
        @connection.delete("/api/v1/boxes/#{box_slug}/zettels/#{slug}")
      end

      def restore(box_slug: configuration_box_slug, slug:)
        @connection.post("/api/v1/boxes/#{box_slug}/zettels/#{slug}/restore")
      end

      private

      def configuration_box_slug
        @configuration&.box_slug || raise(ArgumentError, "missing keyword: :box_slug")
      end
    end
  end
end
