# frozen_string_literal: true

module ZettelBox
  module Resources
    class Zettels < Base
      def list(box_slug: nil, after: nil)
        page("#{box_path(box_slug)}/zettels", "zettels", after)
      end

      def each(box_slug: nil, after: nil, &block)
        return enum_for(:each, box_slug: box_slug, after: after).lazy unless block
        each_row("#{box_path(box_slug)}/zettels", "zettels", after, &block)
      end

      def find(slug:, box_slug: nil)
        Protocol.validate(:zettel, @connection.get(zettel_path(box_slug, slug)))
      end

      def create(title:, operation_uid:, box_slug: nil, content: "", metadata: {}, format_version: 1)
        body = Validation.authored(title, content, metadata, format_version)
          .merge(operation_uid: Validation.uuid!(operation_uid, :operation_uid))
        command("#{box_path(box_slug)}/zettels", body)
      end

      def update(slug:, title:, content:, metadata:, operation_uid:, expected_lock_version:, lease_token:, generation:, box_slug: nil, format_version: 1)
        body = Validation.authored(title, content, metadata, format_version)
          .merge(Validation.operation(operation_uid, expected_lock_version))
          .merge(Validation.lease(lease_token, generation))
        command(zettel_path(box_slug, slug), body)
      end

      def restore_snapshot(slug:, snapshot_uid:, operation_uid:, expected_lock_version:, lease_token:, generation:, box_slug: nil)
        body = Validation.operation(operation_uid, expected_lock_version)
          .merge(Validation.lease(lease_token, generation))
          .merge(snapshot_uid: Validation.uuid!(snapshot_uid, :snapshot_uid))
        command("#{zettel_path(box_slug, slug)}/restore", body)
      end
      alias restore restore_snapshot

      def archive(slug:, operation_uid:, expected_lock_version:, box_slug: nil)
        command("#{zettel_path(box_slug, slug)}/archive", Validation.operation(operation_uid, expected_lock_version))
      end

      def unarchive(slug:, operation_uid:, expected_lock_version:, box_slug: nil)
        response = @connection.delete("#{zettel_path(box_slug, slug)}/archive", Validation.operation(operation_uid, expected_lock_version))
        Protocol.validate(:receipt, response)
      end

      def acquire_lease(slug:, box_slug: nil)
        command("#{zettel_path(box_slug, slug)}/lease", {}, :acquire_lease)
      end

      def renew_lease(slug:, lease_token:, generation:, box_slug: nil)
        command("#{zettel_path(box_slug, slug)}/lease/renew", Validation.lease(lease_token, generation), :renew_lease)
      end

      def release_lease(slug:, lease_token:, generation:, box_slug: nil)
        command("#{zettel_path(box_slug, slug)}/lease/release", Validation.lease(lease_token, generation), :release_lease)
      end

      def force_release_lease(slug:, reason:, box_slug: nil)
        Validation.text!(reason, :reason, nonblank: true)
        raise ArgumentError, "reason must be at most 1,000 characters" if reason.length > 1_000
        command("#{zettel_path(box_slug, slug)}/lease/force-release", { reason: reason }, :release_lease)
      end

      def delete(**_keywords)
        raise UnsupportedOperationError, "The API has no Zettel deletion/trash route; archive is a separate explicit operation that retains readable content"
      end

      private

      def command(path, body, kind = :receipt)
        Protocol.validate(kind, @connection.post(path, body))
      end
    end
  end
end
