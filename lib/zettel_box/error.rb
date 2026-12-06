# frozen_string_literal: true

module ZettelBox
  class Error < StandardError
    attr_reader :status, :code, :retry_after, :details

    def initialize(message = nil, status: nil, code: nil, retry_after: nil, details: nil)
      @status, @code, @retry_after, @details = status, code, retry_after, details
      super(message)
    end

    # Older callers can still read supplied validation details. No hash is invented.
    alias errors details
  end

  class ConfigurationError < Error; end
  class ProtocolError < Error; end
  class UnsupportedOperationError < Error; end
  class TransportError < Error
    def initialize(message, retryable: false)
      @retryable = retryable
      super(message)
    end

    def retryable?
      @retryable
    end
  end

  class BadRequestError < Error; end
  class AuthenticationError < Error; end
  class PermissionError < Error; end
  class NotFoundError < Error; end
  class ConflictError < Error; end
  class AuthorizationExpiredError < Error; end
  class PayloadTooLargeError < Error; end
  class ValidationError < Error; end
  class RateLimitError < Error; end
  class ServerError < Error; end
  class RedirectError < Error; end

  # Source compatibility only: current endpoints do not expose these distinctions.
  class ReadOnlyError < PermissionError; end
  class ParameterMissingError < ValidationError; end
end
