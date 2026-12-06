# frozen_string_literal: true

module ZettelBox
  module Resources
    class Boxes < Base
      def list(after: nil)
        page("/boxes", "boxes", after)
      end

      def each(after: nil, &block)
        return enum_for(:each, after: after).lazy unless block
        each_row("/boxes", "boxes", after, &block)
      end

      def find(slug:)
        Protocol.validate(:box, @connection.get("/boxes/#{Validation.segment!(slug, :slug)}"))
      end

      def create(**_keywords)
        unsupported_write!
      end

      def update(**_keywords)
        unsupported_write!
      end

      def delete(**_keywords)
        unsupported_write!
      end

      private

      def unsupported_write!
        raise UnsupportedOperationError, "The API has no Box create/update/delete routes; manage Boxes through the Node's browser interface"
      end
    end
  end
end
