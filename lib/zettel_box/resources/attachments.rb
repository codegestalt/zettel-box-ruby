# frozen_string_literal: true

module ZettelBox
  module Resources
    class Attachments < Base
      def upload(slug:, io:, filename:, sha256:, operation_uid:, box_slug: nil)
        path = "#{zettel_path(box_slug, slug)}/attachments"
        Validation.uuid!(operation_uid, :operation_uid)
        raise ArgumentError, "sha256 must be a lowercase hexadecimal SHA-256" unless Validation.matches?(sha256, /\A[0-9a-f]{64}\z/)
        valid_name = filename.is_a?(String) && filename.encoding == Encoding::UTF_8 && filename.valid_encoding? &&
          filename.bytesize.between?(1, 255) && !%w[. ..].include?(filename) && !filename.match?(/[\x00-\x1f\x7f\/\\]/)
        raise ArgumentError, "filename must be a UTF-8 name without path separators or control characters" unless valid_name
        raise ArgumentError, "io must be a readable IO" unless io.respond_to?(:read)
        Protocol.validate(:upload, @connection.upload(path, io: io, filename: filename, sha256: sha256, operation_uid: operation_uid))
      end

      def download(slug:, attachment_uid:, box_slug: nil)
        uid = Validation.uuid!(attachment_uid, :attachment_uid)
        @connection.get("#{zettel_path(box_slug, slug)}/attachments/#{uid}", {}, binary: true)
      end
    end
  end
end
