#!/usr/bin/env ruby
# frozen_string_literal: true

# Opt-in HTTP acceptance only. Rodrigo runs this against a disposable Node.
require "rbconfig"

unless ENV["ZETTEL_BOX_DISPOSABLE_TEST"] == "1"
  abort "Refusing HTTP acceptance: set ZETTEL_BOX_DISPOSABLE_TEST=1 for a disposable Node and an empty dedicated Box."
end

# Always load this checkout in a fresh Ruby process, never the server's client or
# an installed copy. Secrets stay in the inherited environment, not arguments.
unless ARGV == ["--worker"]
  abort "No arguments are supported." unless ARGV.empty?
  success = system(RbConfig.ruby, __FILE__, "--worker")
  exit(success ? 0 : 1)
end

require_relative "../lib/zettel_box"
require_relative "server_contract"
require "digest"
require "securerandom"
require "stringio"

class CurrentApiAcceptance
  class Failure < StandardError; end
  SERVER_REVISION = ServerContract::REVISION

  def initialize
    unless ENV.fetch("ZETTEL_BOX_SERVER_REVISION") == SERVER_REVISION
      abort "Server revision differs from the reviewed API inventory. Recheck routes/controllers and update the acceptance contract before proceeding."
    end
    unless ENV.fetch("ZETTEL_BOX_SERVER_CONTRACT_SHA256") == ServerContract::SHA256
      abort "Server source fingerprint differs from the reviewed Subscribers sources. Recheck the implementation and migrations before updating the acceptance contract."
    end
    options = { base_url: ENV.fetch("ZETTEL_BOX_BASE_URL"), box_slug: ENV.fetch("ZETTEL_BOX_BOX_SLUG"), retries: 0 }
    @writer = ZettelBox::Client.new(**options, token: ENV.fetch("ZETTEL_BOX_API_TOKEN"))
    @reader = ZettelBox::Client.new(**options, token: ENV.fetch("ZETTEL_BOX_READ_ONLY_API_TOKEN"))
    @signup = ZettelBox::Client.new(**options, token: ENV.fetch("ZETTEL_BOX_SUBSCRIBER_TOKEN"))
    check([@writer, @reader, @signup].map { |client| client.configuration.token }.uniq.length == 3,
      "Use distinct writable, read-only and subscriber-purpose credentials")
    @checks = 0
  end

  def run
    # Read-only admission checks precede every mutation; this runner never imports,
    # resets, provisions or deletes installation data.
    [@writer, @reader].each do |client|
      box = call { client.boxes.find(slug: client.configuration.box_slug) }.fetch("box")
      check(box.fetch("available"), "Dedicated Box must be available to both credentials")
    end
    initial = call { @writer.zettels.list }
    check(initial.fetch("zettels").empty? && initial.fetch("next_after").nil?, "Use a new, empty dedicated Box for every run")
    expect_error(ZettelBox::NotFoundError, status: 404) do
      @reader.zettels.create(title: "Read-only write must be denied", operation_uid: SecureRandom.uuid)
    end
    pass("read-only credential reads the Box and cannot create content")

    run_uid = SecureRandom.uuid
    original_content = "# Ruby API acceptance\n\nExact Markdown: ü, <script>literal()</script>.\n"
    metadata = { "tags" => ["ruby-api-acceptance"] }
    created = Array.new(31) do |index|
      call { @writer.zettels.create(title: "Ruby API #{run_uid} #{index}", content: original_content, metadata: metadata, operation_uid: SecureRandom.uuid) }.fetch("result")
    end
    first_page = call { @writer.zettels.list }
    check(first_page.fetch("zettels").length == 30 && first_page.fetch("next_after"), "Expected a bounded first page with a cursor")
    second_page = call { @writer.zettels.list(after: first_page.fetch("next_after")) }
    check(second_page.fetch("zettels").length == 1 && second_page.fetch("next_after").nil?, "Expected the remaining Zettel page")
    all = call { @writer.zettels.each.to_a }
    slugs = all.map { |row| row.fetch("slug") }
    check(slugs.uniq.length == 31 && slugs.sort == created.map { |r| r.fetch("zettel_slug") }.sort, "Traversal must include all 31 created Zettels once")
    pass("creation and pagination across more than 30 Zettels")

    first = created.first
    slug = first.fetch("zettel_slug")
    document = call { @writer.zettels.find(slug: slug) }.fetch("zettel")
    check(document.fetch("content") == original_content && document.fetch("metadata") == metadata, "Initial authored state must round trip")
    final_receipt = nil
    with_lease(slug) do |lease|
      renewed = call { @writer.zettels.renew_lease(slug: slug, lease_token: lease.fetch("token"), generation: lease.fetch("generation")) }.fetch("result")
      check(renewed.fetch("generation") == lease.fetch("generation") && !renewed.key?("token"), "Renew must retain generation without reissuing the token")
      expect_error(ZettelBox::ConflictError, status: 409, code: "locked") { @writer.zettels.acquire_lease(slug: slug) }
      inputs = {
        slug: slug, title: "Accepted full save", content: "# Saved draft\n", metadata: { "tags" => ["saved"] }, format_version: document.fetch("format_version"),
        operation_uid: SecureRandom.uuid, expected_lock_version: document.fetch("lock_version"), lease_token: lease.fetch("token"), generation: lease.fetch("generation")
      }
      saved = call { @writer.zettels.update(**inputs) }.fetch("result")
      check(call { @writer.zettels.update(**inputs) }.fetch("result") == saved, "Same-operation replay must return its original receipt")
      expect_error(ZettelBox::ConflictError, status: 409, code: "operation_conflict") { @writer.zettels.update(**inputs.merge(title: "Changed replay payload")) }
      expect_error(ZettelBox::ConflictError, status: 409, code: "stale_version") { @writer.zettels.update(**inputs.merge(operation_uid: SecureRandom.uuid)) }
      saved_document = call { @writer.zettels.find(slug: slug) }.fetch("zettel")
      check(saved_document.fetch("content") == inputs.fetch(:content) && saved_document.fetch("metadata") == inputs.fetch(:metadata), "Save must replace authored content and metadata")
      pass("lease acquisition/renewal, full save, receipt replay and conflict codes")

      restored = call do
        @writer.zettels.restore_snapshot(slug: slug, snapshot_uid: first.fetch("snapshot_uid"), operation_uid: SecureRandom.uuid,
          expected_lock_version: saved.fetch("lock_version"), lease_token: lease.fetch("token"), generation: lease.fetch("generation"))
      end.fetch("result")
      restored_document = call { @writer.zettels.find(slug: slug) }.fetch("zettel")
      check(restored.fetch("status") == "restored" && restored.fetch("snapshot_uid") != first.fetch("snapshot_uid"), "Restoration must create a revision from the selected snapshot")
      check(restored_document.fetch("content") == original_content && restored_document.fetch("metadata") == metadata, "Snapshot restoration must restore the chosen authored state")
      pass("snapshot restoration")

      bytes = "Ruby attachment\n\x00\xff".b
      io = StringIO.new(bytes)
      uploaded = call do
        @writer.attachments.upload(slug: slug, io: io, filename: "ruby résumé.bin", sha256: Digest::SHA256.hexdigest(bytes), operation_uid: SecureRandom.uuid)
      end
      check(!io.closed?, "Upload must preserve caller IO ownership")
      path = uploaded.fetch("path")
      attachment_uid = path.split("/")[1]
      final_receipt = call do
        @writer.zettels.update(slug: slug, title: restored_document.fetch("title"), content: "#{original_content}\n[File](#{path})\n",
          metadata: restored_document.fetch("metadata"), format_version: restored_document.fetch("format_version"), operation_uid: SecureRandom.uuid,
          expected_lock_version: restored.fetch("lock_version"), lease_token: lease.fetch("token"), generation: lease.fetch("generation"))
      end.fetch("result")
      downloaded = call { @writer.attachments.download(slug: slug, attachment_uid: attachment_uid) }
      check(downloaded == bytes && downloaded.encoding == Encoding::BINARY, "Adopted attachment must download as exact binary bytes")
      pass("multipart upload, explicit document adoption and binary download")
    end

    archived = call { @writer.zettels.archive(slug: slug, operation_uid: SecureRandom.uuid, expected_lock_version: final_receipt.fetch("lock_version")) }.fetch("result")
    archived_document = call { @writer.zettels.find(slug: slug) }.fetch("zettel")
    check(archived_document.fetch("archived_at") && archived_document.fetch("content").include?("[File](attachments/"), "Archive must retain readable content")
    expect_error(ZettelBox::ConflictError, status: 409, code: "archived") { @writer.zettels.acquire_lease(slug: slug) }
    call { @writer.zettels.unarchive(slug: slug, operation_uid: SecureRandom.uuid, expected_lock_version: archived.fetch("lock_version")) }
    check(call { @writer.zettels.find(slug: slug) }.fetch("zettel").fetch("archived_at").nil?, "Unarchive must clear archive state")
    pass("lease release, archive, archived-edit conflict and DELETE unarchive")
    verify_subscribers(slug)
    puts "Passed #{@checks} acceptance groups against server #{SERVER_REVISION[0, 8]} with zettel-box-ruby #{ZettelBox::VERSION}."
    puts "Retained 31 test Zettels, one adopted attachment and a subscriber signup in the dedicated Box."
    puts "Verify the normalized subscriber and unchanged UID/timestamps separately; the API deliberately returns only acceptance."
    puts "Box pagination, identity, forced release, pre-auth approval/exchange, revocation and membership-removal HTTP checks require separate fixtures/manual verification."
  end

  private

  def verify_subscribers(slug)
    accepted = { "result" => { "accepted" => true } }
    check(call { @signup.subscribers.create(email: "  Ruby-Acceptance@Example.TEST  ") } == accepted,
      "Expected subscriber acceptance")
    check(call { @signup.subscribers.create(email: "ruby-acceptance@example.test", box_slug: @signup.configuration.box_slug) } == accepted,
      "Expected the same acceptance for a deliberate repeat")
    [-> { @signup.identity }, -> { @signup.boxes.list },
      -> { @signup.boxes.find(slug: @signup.configuration.box_slug) },
      -> { @signup.zettels.list }, -> { @signup.zettels.find(slug: slug) },
      -> { @signup.zettels.create(title: "Signup credential must not create content", operation_uid: SecureRandom.uuid) },
      -> { @reader.subscribers.create(email: "denied@example.test") }].each do |operation|
      expect_error(ZettelBox::NotFoundError, status: 404, code: "not_found", &operation)
    end
    pass("subscriber acceptance, deliberate repeat and restricted credential denials")
  end

  def call
    sleep 0.65 # Avoid aggressive requests; retries remain disabled.
    yield
  end

  def check(condition, message)
    raise Failure, message unless condition
  end

  def pass(message)
    @checks += 1
    puts "PASS: #{message}"
  end

  def expect_error(klass, status:, code: nil)
    begin
      call { yield }
    rescue klass => error
      check(error.status == status && (!code || error.code == code), "Unexpected status/code for an expected denial/conflict")
      return
    end
    raise Failure, "Expected #{klass} was not returned"
  end

  def with_lease(slug)
    lease = call { @writer.zettels.acquire_lease(slug: slug) }.fetch("result")
    begin
      yield lease
    ensure
      original_error = $!
      begin
        call { @writer.zettels.release_lease(slug: slug, lease_token: lease.fetch("token"), generation: lease.fetch("generation")) }
      rescue StandardError => cleanup_error
        warn "Lease cleanup failed (#{cleanup_error.class}); the server lease will expire."
        raise unless original_error
      end
    end
  end
end

begin
  CurrentApiAcceptance.new.run
rescue KeyError
  abort "Missing acceptance configuration; see docs/acceptance.md for required environment variables."
rescue CurrentApiAcceptance::Failure => error
  abort "Acceptance failed: #{error.message}."
rescue ZettelBox::Error => error
  abort "Acceptance failed: #{error.class}, HTTP #{error.status || 'none'}, code #{error.code || 'none'}. Keep the operation inputs after an uncertain response."
rescue StandardError => error
  # Assertion/configuration failures contain only fixed messages, never payloads.
  abort "Acceptance failed (#{error.class}); inspect the last PASS group and the disposable Node."
end
