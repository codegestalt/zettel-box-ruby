# frozen_string_literal: true

module ZettelBox
  module Resources
    class Search < Base
      def zettels(**_keywords)
        raise UnsupportedOperationError, "The API has no search route; use the Node's browser search or deliberately search content you have fetched"
      end
    end
  end
end
