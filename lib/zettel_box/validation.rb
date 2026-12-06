# frozen_string_literal: true

module ZettelBox
  module Validation
    SEGMENT = /\A[A-Za-z0-9][A-Za-z0-9_-]{0,127}\z/
    UUID = /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/
    PROOF_KEY = /\A[A-Za-z0-9_-]{43}\z/
    API_TOKEN = /\Azb_api_[A-Za-z0-9_-]{43}\z/

    module_function

    def matches?(value, pattern)
      value.is_a?(String) && value.valid_encoding? && pattern.match?(value)
    end

    def segment!(value, name)
      raise ArgumentError, "#{name} must be an opaque identifier (1–128 letters, digits, _ or -, starting with a letter or digit)" unless matches?(value, SEGMENT)
      value
    end

    def uuid!(value, name)
      raise ArgumentError, "#{name} must be a caller-supplied lowercase UUID" unless matches?(value, UUID)
      value
    end

    def integer!(value, name, minimum: 0)
      raise ArgumentError, "#{name} must be an integer >= #{minimum}" unless value.is_a?(Integer) && value >= minimum
      value
    end

    def text!(value, name, nonblank: false)
      valid = value.is_a?(String) && value.valid_encoding? && !value.include?("\0")
      valid &&= !value.strip.empty? if nonblank
      raise ArgumentError, "#{name} must be #{nonblank ? 'a nonblank' : 'a'} string" unless valid
      value
    end

    def credential?(value)
      value.is_a?(String) && value.ascii_only? && !value.empty? && !value.match?(/[\x00-\x20\x7f]/)
    end

    def lease(lease_token, generation)
      text!(lease_token, :lease_token, nonblank: true)
      { token: lease_token, generation: integer!(generation, :generation, minimum: 1) }
    end

    def operation(operation_uid, expected_lock_version)
      { operation_uid: uuid!(operation_uid, :operation_uid),
        expected_lock_version: integer!(expected_lock_version, :expected_lock_version) }
    end

    def json?(value, depth = 0)
      return false if depth > 30
      case value
      when Hash
        value.all? { |key, item| key.is_a?(String) && key.valid_encoding? && json?(item, depth + 1) }
      when Array then value.all? { |item| json?(item, depth + 1) }
      when String then value.valid_encoding?
      when Float then value.finite?
      when Integer, TrueClass, FalseClass, NilClass then true
      else false
      end
    end

    def authored(title, content, metadata, format_version)
      text!(title, :title, nonblank: true)
      text!(content, :content)
      unless metadata.is_a?(Hash) && json?(metadata) && (metadata.keys & %w[zettel_box _zettel_box]).empty?
        raise ArgumentError, "metadata must be a JSON object with string keys, without reserved zettel_box or _zettel_box keys"
      end
      raise ArgumentError, "format_version must be the integer 1" unless format_version.is_a?(Integer) && format_version == 1
      { title: title, content: content, metadata: metadata, format_version: format_version }
    end
  end
end
