# frozen_string_literal: true

module ZettelBox
  # Validate the wire envelope without stripping additional server fields.
  module Protocol
    module_function

    def validate(kind, payload)
      valid = payload.is_a?(Hash) && case kind
      when :box then box?(payload["box"])
      when :zettel then document?(payload["zettel"])
      when :receipt then receipt?(payload["result"])
      when :subscriber_signup then payload["result"].is_a?(Hash) && payload["result"]["accepted"] == true
      when :acquire_lease then lease?(payload["result"], expiry: true, token: true)
      when :renew_lease then lease?(payload["result"], expiry: true)
      when :release_lease then lease?(payload["result"])
      when :upload then string?(payload["path"]) && string?(payload["content_type"])
      when :authorization_start then uuid?(payload["id"]) && iso8601?(payload["expires_at"])
      when :authorization_status then %w[pending granted denied consumed].include?(payload["status"])
      when :authorization_exchange then Validation.matches?(payload["token"], Validation::API_TOKEN) && boolean?(payload["read_only"])
      when :identity then identity?(payload)
      else false
      end
      raise ProtocolError, "Invalid #{kind} response from the Node; check its API version" unless valid
      payload
    end

    def page(key, payload, after:)
      valid = payload.is_a?(Hash) && payload[key].is_a?(Array) && payload.key?("next_after")
      valid &&= payload[key].all? { |row| key == "boxes" ? box?(row) : summary?(row) }
      following = valid && payload["next_after"]
      valid &&= following.nil? || (segment?(following) && (!after || following > after))
      raise ProtocolError, "Invalid #{key} page or non-advancing cursor from the Node" unless valid
      payload
    end

    def string?(value)
      value.is_a?(String) && !value.empty?
    end

    def segment?(value)
      Validation.matches?(value, Validation::SEGMENT)
    end

    def uuid?(value)
      Validation.matches?(value, Validation::UUID)
    end

    def boolean?(value)
      value == true || value == false
    end

    def version?(value)
      value.is_a?(Integer) && value >= 0
    end

    def box?(row)
      row.is_a?(Hash) && segment?(row["slug"]) && boolean?(row["available"]) &&
        (row["available"] ? row["name"].is_a?(String) : row.key?("name") && row["name"].nil?)
    end

    def summary?(row)
      row.is_a?(Hash) && segment?(row["slug"]) && row["title"].is_a?(String) &&
        uuid?(row["snapshot_uid"]) && version?(row["lock_version"])
    end

    def document?(row)
      summary?(row) && segment?(row["box_slug"]) && row["content"].is_a?(String) &&
        row["metadata"].is_a?(Hash) && Validation.json?(row["metadata"]) &&
        row["format_version"].is_a?(Integer) && row["format_version"] == 1 &&
        row.key?("archived_at") && (row["archived_at"].nil? || row["archived_at"].is_a?(String))
    end

    def receipt?(row)
      row.is_a?(Hash) && string?(row["status"]) && uuid?(row["snapshot_uid"]) &&
        version?(row["lock_version"]) && segment?(row["zettel_slug"])
    end

    def lease?(row, expiry: false, token: false)
      valid = row.is_a?(Hash) && row["generation"].is_a?(Integer) && row["generation"].positive?
      valid &&= string?(row["token"]) if token
      valid &&= row["expires_at"].is_a?(Numeric) && row["expires_at"].finite? if expiry
      valid
    end

    def iso8601?(value)
      value.is_a?(String) && !!Time.iso8601(value)
    rescue ArgumentError
      false
    end

    def identity?(row)
      actor, credential = row["actor"], row["credential"]
      row["protocol"] == "zettel-box/remote-identity" && row["version"].is_a?(Integer) && row["version"] == 1 &&
        uuid?(row["installation_uid"]) && actor.is_a?(Hash) && uuid?(actor["uid"]) && actor["kind"] == "human" &&
        credential.is_a?(Hash) && credential["scope"] == "user" && boolean?(credential["read_only"])
    end
  end
end
