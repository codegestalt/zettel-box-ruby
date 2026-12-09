# frozen_string_literal: true

module ZettelBox
  module Resources
    class Base
      MAX_PAGES = 1_000
      MAX_ITEMS = 100_000

      def initialize(connection, configuration)
        @connection, @configuration = connection, configuration
      end

      def inspect
        "#<#{self.class}>"
      end

      private

      def box_path(box_slug)
        slug = box_slug.nil? ? @configuration.box_slug : box_slug
        raise ArgumentError, "missing box_slug: supply it per call or configure a default" if slug.nil?
        "/boxes/#{Validation.segment!(slug, :box_slug)}"
      end

      def zettel_path(box_slug, slug)
        "#{box_path(box_slug)}/zettels/#{Validation.segment!(slug, :slug)}"
      end

      def page(path, key, after)
        Validation.segment!(after, :after) unless after.nil?
        Protocol.page(key, @connection.get(path, { after: after }), after: after)
      end

      def each_row(path, key, after)
        count = 0
        MAX_PAGES.times do
          result = page(path, key, after)
          rows = result.fetch(key)
          count += rows.length
          raise ProtocolError, "API collection exceeds the #{MAX_ITEMS} item budget" if count > MAX_ITEMS
          rows.each { |row| yield row }
          after = result.fetch("next_after")
          return self if after.nil?
        end
        raise ProtocolError, "API collection exceeds the #{MAX_PAGES} page budget"
      end
    end
  end
end
