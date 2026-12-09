# frozen_string_literal: true

module ZettelBox
  class Client
    UNSET = Object.new.freeze
    private_constant :UNSET
    attr_reader :configuration

    def initialize(base_url: UNSET, token: UNSET, box_slug: UNSET, timeout: UNSET, retries: UNSET)
      values = { base_url: base_url, token: token, box_slug: box_slug, timeout: timeout, retries: retries }
      @configuration = self.class.configuration.snapshot(values.reject { |_, value| value.equal?(UNSET) })
      @connection = Connection.new(@configuration)
    end

    def identity
      Protocol.validate(:identity, @connection.get("/me/identity"))
    end

    def zettels
      @zettels ||= Resources::Zettels.new(@connection, configuration)
    end

    def boxes
      @boxes ||= Resources::Boxes.new(@connection, configuration)
    end

    def attachments
      @attachments ||= Resources::Attachments.new(@connection, configuration)
    end

    def subscribers
      @subscribers ||= Resources::Subscribers.new(@connection, configuration)
    end

    def authorizations
      @authorizations ||= Resources::Authorizations.new(@connection, configuration)
    end

    def search
      @search ||= Resources::Search.new(@connection, configuration)
    end

    def clear_cache!
      raise UnsupportedOperationError, "Authenticated API responses are not cached; remove clear_cache! and cache configuration"
    end

    def inspect
      "#<#{self.class} #{configuration.inspect}>"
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
  end
end
