# frozen_string_literal: true

module ZettelBox
  module Resources
    class Authorizations < Base
      def start(device_name:, challenge:, read_only: true)
        Validation.text!(device_name, :device_name, nonblank: true)
        raise ArgumentError, "device_name must be at most 100 characters" if device_name.strip.length > 100
        proof_key!(challenge, :challenge)
        raise ArgumentError, "read_only must be a JSON boolean" unless Protocol.boolean?(read_only)
        response = @connection.post("/auth/cli_sessions", { device_name: device_name, challenge: challenge, read_only: read_only }, authenticated: false)
        Protocol.validate(:authorization_start, response)
      end

      def status(id:)
        response = @connection.get("/auth/cli_sessions/#{Validation.uuid!(id, :id)}", {}, authenticated: false)
        Protocol.validate(:authorization_status, response)
      end

      def exchange(id:, verifier:)
        proof_key!(verifier, :verifier)
        response = @connection.post("/auth/cli_sessions/#{Validation.uuid!(id, :id)}/exchange", { verifier: verifier }, authenticated: false)
        Protocol.validate(:authorization_exchange, response)
      end

      private

      def proof_key!(value, name)
        raise ArgumentError, "#{name} must contain exactly 43 URL-safe characters" unless Validation.matches?(value, Validation::PROOF_KEY)
      end
    end
  end
end
