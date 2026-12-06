# frozen_string_literal: true

module ZettelBox
  class Connection
    RETRY_STATUSES = [429, 502, 503, 504].freeze
    TRANSIENT_SYSTEM_ERRORS = [Errno::ECONNRESET, Errno::ECONNREFUSED, Errno::ECONNABORTED,
      Errno::ETIMEDOUT, Errno::EHOSTUNREACH, Errno::ENETUNREACH, Errno::EPIPE].freeze
    MAX_RETRY_DELAY = 5.0
    HTTP_ERRORS = {
      400 => BadRequestError, 401 => AuthenticationError, 403 => PermissionError,
      404 => NotFoundError, 409 => ConflictError, 410 => AuthorizationExpiredError,
      413 => PayloadTooLargeError, 422 => ValidationError, 429 => RateLimitError
    }.freeze

    def initialize(configuration)
      @configuration = configuration
    end

    def get(path, query = {}, authenticated: true, binary: false)
      request(:get, path, query: query, authenticated: authenticated, binary: binary)
    end

    def post(path, body = {}, authenticated: true)
      request(:post, path, body: body, authenticated: authenticated)
    end

    def delete(path, body)
      request(:delete, path, body: body)
    end

    def upload(path, io:, filename:, sha256:, operation_uid:)
      parts = [["file", io, { filename: filename, content_type: "application/octet-stream" }],
        ["sha256", sha256], ["operation_uid", operation_uid]]
      request(:post, path, multipart: parts)
    end

    def inspect
      "#<#{self.class} base_url=#{@configuration.base_url.inspect}>"
    end

    private

    def request(method, path, query: {}, body: nil, multipart: nil, authenticated: true, binary: false)
      if authenticated && !Validation.credential?(@configuration.token)
        raise ConfigurationError, "A nonblank token is required for authenticated API operations"
      end
      # Paths come only from fixed routes plus validated opaque identifiers.
      unless path.is_a?(String) && path.match?(%r{\A/(?:[A-Za-z0-9_-]+/)*[A-Za-z0-9_-]+\z})
        raise ArgumentError, "Invalid API route"
      end
      uri = URI.parse(@configuration.base_url)
      uri.path = "/api/v1#{path}"
      uri.query = URI.encode_www_form(query.reject { |_, value| value.nil? }) unless query.empty?
      secrets = [@configuration.token]
      secrets.concat(body.values_at(:token, :verifier, :challenge)) if body
      attempts = 0
      loop do
        begin
          response = perform(method, uri, body, multipart, authenticated, binary)
        rescue TransportError => error
          raise unless method == :get && error.retryable? && attempts < @configuration.retries
          sleep(backoff(attempts))
          attempts += 1
          next
        end
        status = response.code.to_i
        if method == :get && RETRY_STATUSES.include?(status) && attempts < @configuration.retries
          delay = retry_delay(response["Retry-After"], attempts)
          if delay
            sleep(delay)
            attempts += 1
            next
          end
        end
        return decode(response, binary: binary, secrets: secrets.compact)
      end
    end

    def perform(method, uri, body, multipart, authenticated, binary)
      request_class = { get: Net::HTTP::Get, post: Net::HTTP::Post, delete: Net::HTTP::Delete }.fetch(method)
      outgoing = request_class.new(uri.request_uri)
      outgoing["Accept"] = binary ? "application/octet-stream" : "application/json"
      outgoing["Authorization"] = "Bearer #{@configuration.token}" if authenticated
      if multipart
        outgoing.set_form(multipart, "multipart/form-data")
      elsif !binary
        outgoing["Content-Type"] = "application/json"
        outgoing.body = JSON.generate(body) unless body.nil?
      end
      # Disable environment proxies and Net::HTTP's implicit GET retries.
      http = Net::HTTP.new(uri.hostname, uri.port, nil)
      http.use_ssl = uri.scheme == "https"
      http.verify_mode = OpenSSL::SSL::VERIFY_PEER
      http.open_timeout = @configuration.timeout
      http.read_timeout = @configuration.timeout
      http.write_timeout = @configuration.timeout
      http.max_retries = 0
      http.start { |session| session.request(outgoing) }
    rescue OpenSSL::SSL::SSLError, Net::HTTPBadResponse => error
      raise TransportError.new("Cannot reach the selected Node (#{error.class})"), cause: nil
    rescue IOError, EOFError, SocketError, SystemCallError, Timeout::Error => error
      transient = error.is_a?(IOError) || error.is_a?(SocketError) || error.is_a?(Timeout::Error) ||
        TRANSIENT_SYSTEM_ERRORS.any? { |kind| error.is_a?(kind) }
      raise TransportError.new("Cannot reach the selected Node (#{error.class})", retryable: transient), cause: nil
    end

    def decode(response, binary:, secrets:)
      status = response.code.to_i
      if (200..299).cover?(status)
        return (response.body || "").b if binary
        begin
          raw = response.body.to_s.dup.force_encoding(Encoding::UTF_8)
          raise JSON::ParserError unless raw.valid_encoding?
          parsed = JSON.parse(raw)
        rescue JSON::ParserError, EncodingError
          raise ProtocolError, "The Node returned invalid JSON; check its URL and API version", cause: nil
        end
        raise ProtocolError, "The Node returned a non-object JSON response" unless parsed.is_a?(Hash)
        return parsed
      end
      klass = if (300..399).cover?(status)
        RedirectError
      elsif (500..599).cover?(status)
        ServerError
      else
        HTTP_ERRORS.fetch(status, Error)
      end
      fallback = klass == RedirectError ? "The API redirected; configure the exact Node URL" : "Node request failed (HTTP #{status})"
      parsed = parse_error(response.body)
      problem = parsed["error"]
      code = problem.is_a?(Hash) && problem["code"].is_a?(String) ? safe_text(problem["code"], secrets) : nil
      message = problem.is_a?(Hash) ? problem["message"] : problem
      message = safe_text(message, secrets)
      details = if problem.is_a?(Hash) && problem.key?("details")
        problem["details"]
      elsif parsed.key?("details")
        parsed["details"]
      else
        parsed["errors"]
      end
      raise klass.new(klass == RedirectError ? fallback : message || fallback, status: status, code: code,
        retry_after: safe_text(response["Retry-After"], secrets), details: details)
    end

    def parse_error(body)
      raw = body.to_s.dup.force_encoding(Encoding::UTF_8)
      return {} unless raw.valid_encoding?
      parsed = JSON.parse(raw)
      parsed.is_a?(Hash) ? parsed : {}
    rescue JSON::ParserError, EncodingError
      {}
    end

    def safe_text(value, secrets)
      return nil unless value.is_a?(String) && value.valid_encoding? && !value.empty? && value.length <= 1_000
      return nil if value.match?(/[<>\x00-\x1f\x7f]/)
      secrets.reject(&:empty?).each { |secret| value = value.gsub(secret, "[REDACTED]") }
      value.gsub(/zb_api_[A-Za-z0-9_-]{43}/, "[REDACTED]")
    end

    def backoff(attempt)
      [0.25 * (2**[attempt, 5].min), MAX_RETRY_DELAY].min
    end

    def retry_delay(header, attempt)
      return backoff(attempt) if header && (!header.ascii_only? || header.length > 1_000)
      delay = if header && header.match?(/\A[0-9]+\z/)
        header.to_i.to_f
      elsif header
        begin
          [Time.httpdate(header) - Time.now, 0.0].max
        rescue ArgumentError
          backoff(attempt)
        end
      else
        backoff(attempt)
      end
      # Do not retry earlier than a server-requested delay that exceeds our bound.
      delay <= MAX_RETRY_DELAY ? delay : nil
    end
  end
end
