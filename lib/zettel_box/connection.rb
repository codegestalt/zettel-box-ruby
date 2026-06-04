require "json"
require "httparty"
require_relative "error"

module ZettelBox
  class Connection
    def initialize(configuration)
      @configuration = configuration
    end

    def get(path, params = {})
      request(:get, path, query: params)
    end

    def post(path, body = {})
      request(:post, path, body: body.to_json, headers: { "Content-Type" => "application/json" })
    end

    def patch(path, body = {})
      request(:patch, path, body: body.to_json, headers: { "Content-Type" => "application/json" })
    end

    def delete(path)
      request(:delete, path)
    end

    private

    def request(method, path, options = {})
      url = "#{@configuration.base_url}#{path}"
      default_headers = {
        "Authorization" => "Token #{@configuration.token}",
        "Accept" => "application/json"
      }
      options[:headers] = default_headers.merge(options[:headers] || {})
      options[:timeout] = @configuration.timeout

      response = HTTParty.send(method, url, options)
      handle_response(response)
    end

    def handle_response(response)
      body = response.body
      parsed_body = JSON.parse(body) rescue {}
      error = parsed_body.is_a?(Hash) ? (parsed_body["error"] || {}) : {}

      case response.code
      when 200..299
        parsed_body
      when 401
        raise AuthenticationError, error["message"] || "Authentication failed"
      when 403
        if error["code"] == "read_only"
          raise ReadOnlyError, error["message"] || "Read-only token"
        else
          raise PermissionError, error["message"] || "Insufficient permissions"
        end
      when 404
        raise NotFoundError, error["message"] || "Resource not found"
      when 422
        if error["code"] == "parameter_missing"
          raise ParameterMissingError, error["message"] || "Parameter missing"
        else
          errors = parsed_body["errors"] || {}
          raise ValidationError.new(error["message"] || "Validation failed", errors)
        end
      when 500..599
        raise ServerError, "Server error: #{response.code}"
      else
        raise Error, "Unknown error: #{response.code}"
      end
    end
  end
end
