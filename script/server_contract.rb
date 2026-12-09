# frozen_string_literal: true

require "digest"

# The original review included uncommitted Subscribers sources, now committed.
# Retain their API, authorization, storage and migration fingerprint as well.
module ServerContract
  REVISION = "3fa79db32d4cb51741b09a5f7ea4befeee03182f"
  SHA256 = "41f6a82414800c9f880d01ac3a6caab376cd6eb423ae7caf043a384231c7eb56"
  SOURCES = %w[
    app/controllers/api/v1/base_controller.rb
    app/controllers/api/v1/box/subscribers_controller.rb
    app/models/box.rb
    app/models/box/models.rb
    app/models/box/subscriber.rb
    app/models/node/auth/api_credential.rb
    app/services/box/content/commands.rb
    app/services/box/storage/content_binding.rb
    app/services/box/storage/database.rb
    app/services/box/storage/scope.rb
    app/services/node/auth/api_credentials.rb
    app/services/node/permissions/policy.rb
    config/routes/api/v1/box.rb
    db/box_rails_migrate/20261209010000_create_subscribers.rb
    db/box_schema.rb
    db/box_structure.sql
    db/migrate/20261209010000_add_api_credential_purpose.rb
    db/schema.rb
  ].freeze

  def self.fingerprint(root)
    digest = Digest::SHA256.new
    SOURCES.each do |path|
      digest.update(path).update("\0").update(File.binread(File.join(root, path))).update("\0")
    end
    digest.hexdigest
  end
end

if $PROGRAM_NAME == __FILE__
  abort "Usage: ruby script/server_contract.rb /path/to/server-source" unless ARGV.length == 1
  puts ServerContract.fingerprint(ARGV.fetch(0))
end
