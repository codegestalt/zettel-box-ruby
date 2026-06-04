module ZettelBox
  class Error < StandardError; end
  class AuthenticationError < Error; end
  class ReadOnlyError < Error; end
  class PermissionError < Error; end
  class NotFoundError < Error; end
  class ValidationError < Error
    attr_reader :errors

    def initialize(message = nil, errors = {})
      super(message)
      @errors = errors
    end
  end
  class ParameterMissingError < Error; end
  class ServerError < Error; end
end
