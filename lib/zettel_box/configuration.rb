# frozen_string_literal: true

module ZettelBox
  class Configuration
    ATTRIBUTES = %i[base_url token box_slug timeout retries].freeze
    LOCAL_HOSTS = %w[localhost 127.0.0.1 zettel-box.localhost].freeze
    attr_accessor(*ATTRIBUTES)

    def initialize
      @timeout = 30
      @retries = 0
    end

    def snapshot(overrides)
      copy = self.class.new
      ATTRIBUTES.each do |key|
        value = overrides.fetch(key) { public_send(key) }
        copy.public_send("#{key}=", value.is_a?(String) ? value.dup.freeze : value)
      end
      copy.base_url = self.class.normalize_url(copy.base_url).freeze
      unless copy.timeout.is_a?(Numeric) && copy.timeout.real? && copy.timeout.finite? && copy.timeout.positive?
        raise ConfigurationError, "timeout must be a positive number of seconds"
      end
      unless copy.retries.is_a?(Integer) && copy.retries >= 0
        raise ConfigurationError, "retries must be a nonnegative integer"
      end
      if !copy.token.nil? && !Validation.credential?(copy.token)
        raise ConfigurationError, "token must be a nonblank credential without whitespace or control characters"
      end
      Validation.segment!(copy.box_slug, :box_slug) unless copy.box_slug.nil?
      copy.freeze
    end

    def self.normalize_url(value)
      unless value.is_a?(String) && value.valid_encoding? && !value.empty? && !value.match?(/[\s\\]/)
        raise ConfigurationError, "base_url must be an explicit Node URL"
      end
      uri = URI.parse(value)
      valid = uri.is_a?(URI::HTTP) && uri.host && !uri.host.empty? && !uri.userinfo &&
        !uri.query && !uri.fragment && ["", "/", "/api/v1", "/api/v1/"].include?(uri.path) &&
        uri.port.between?(1, 65_535)
      unless valid && (uri.scheme == "https" || (uri.scheme == "http" && LOCAL_HOSTS.include?(uri.host.downcase)))
        raise ConfigurationError, "Use the Node HTTPS origin, or HTTP on localhost, 127.0.0.1 or zettel-box.localhost; only /api/v1 is an accepted path"
      end
      uri.host = uri.host.downcase
      uri.path = ""
      uri.to_s
    rescue URI::InvalidURIError, URI::InvalidComponentError
      raise ConfigurationError, "Invalid Node URL", cause: nil
    end

    def inspect
      "#<#{self.class} base_url=#{base_url.inspect} box_slug=#{box_slug.inspect} timeout=#{timeout.inspect} retries=#{retries.inspect} token=[REDACTED]>"
    end
  end
end
