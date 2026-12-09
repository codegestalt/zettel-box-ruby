# zettel-box-ruby

A small Ruby wrapper for the Zettel.Box HTTP API under `/api/v1`, independent of
Rails. Package name: **`zettel-box-ruby`**. Require path: `zettel_box`. Namespace:
`ZettelBox`. Ruby 3.0 or newer.

Gem releases now follow the main application's version numbers. Version 1.1.4
targets Zettel.Box 1.1.4 and adds create-only subscriber signups. Matching numbers
identify the intended pairing; the supported API and verification are documented
separately. The previous released gem was 0.2.0. Upgrading from 0.1.x still
requires the [0.2 migration notes](docs/migration-0.2.md). Subscribers requires
the server's new implementation and both migrations; it is not in `v1.1.2`.
See the [endpoint inventory and verification record](docs/verification.md)
for the exact reviewed server sources and remaining HTTP acceptance.
The [1.1.4 release notes](docs/release-1.1.4.md) summarize changes and checks.

## Installation and Node selection

Add the tagged Git dependency to your application's `Gemfile`:

```ruby
gem "zettel-box-ruby",
  git: "https://github.com/codegestalt/zettel-box-ruby.git",
  tag: "v1.1.4",
  require: "zettel_box"
```

Run `bundle install`. Bundler installs the tagged source directly from GitHub;
RubyGems publication is not required. Commit your application's `Gemfile.lock`
to retain the resolved revision.

The `require:` option names the Ruby file to load, since the package name and
require path differ. Rails loads it automatically through Bundler, so no extra
`require` is needed in Rails application code. For a standalone Ruby script,
load the library explicitly and run the script with `bundle exec ruby`:

```ruby
require "zettel_box"

client = ZettelBox::Client.new(
  base_url: ENV.fetch("ZETTEL_BOX_BASE_URL"),
  token: ENV.fetch("ZETTEL_BOX_API_TOKEN"),
  box_slug: ENV.fetch("ZETTEL_BOX_BOX_SLUG")
)
```

Choose the address of your Node explicitly. Both `https://notes.example.test`
and `https://notes.example.test/api/v1/` produce exactly one `/api/v1` prefix.
There is no default hosted address. Remote Nodes require HTTPS with certificate
verification. HTTP is allowed only for `localhost`, `127.0.0.1`, and
`zettel-box.localhost`; the last host is admitted by the server only in development.
User information, query strings, fragments and other URL paths are rejected.
Redirects are never followed, including same-origin redirects to login.

Issue a current `zb_api_…` credential at the selected Node's `/api-credentials`
browser page after the required identity verification. Use the appropriate
agent approval/issuance flow for an agent, or the proof-key browser authorization
flow below for a client. Credentials have `zb_api_` followed by 43 URL-safe
characters. Human, Box-scoped and agent credentials can perform their authorized
content actions. The wrapper sends `Authorization: Bearer …`; the server also
still accepts the older `Token` scheme. Browser cookies and query tokens are not
API authentication.

Global defaults apply to **subsequent** clients:

```ruby
ZettelBox::Client.configure do |config|
  config.base_url = ENV.fetch("ZETTEL_BOX_BASE_URL")
  config.token = ENV["ZETTEL_BOX_API_TOKEN"]
  config.box_slug = ENV["ZETTEL_BOX_BOX_SLUG"]
  config.timeout = 30
  config.retries = 0
end

client = ZettelBox::Client.new(timeout: 20, retries: 1)
pre_auth_client = ZettelBox::Client.new(token: nil) # Explicit nil overrides a global token.
```

Each client captures an immutable configuration, including copies of string
values. Changing global defaults cannot change an existing client's origin or
credential. Construction makes no request. `token` and `box_slug` are optional
at construction; authenticated operations require a nonblank token, and
Box-scoped operations require a per-call or default Box slug. Object inspection
redacts the credential. Do not log secret response hashes or request inputs.

## Reads and pagination

All JSON methods return the server's parsed envelope with **string keys** and
preserve additional fields:

```ruby
page = client.boxes.list                         # One page, at most 30 rows currently.
next_page = client.boxes.list(after: page.fetch("next_after")) if page["next_after"]
box = client.boxes.find(slug: "bExample").fetch("box")
document = client.zettels.find(slug: "zExample").fetch("zettel")

client.zettels.list(after: nil)
client.zettels.find(box_slug: "bOther", slug: "zOther") # Per-call override.
client.zettels.each.take(3).to_a                      # Limits local consumption.
client.boxes.each { |summary| puts summary.fetch("slug") }
client.zettels.each { |summary| puts summary.fetch("title") }
```

`list` returns one page; pass `next_after` back as `after`. Both `each` methods
return a lazy Enumerator without a block and yield rows with a block. They stop
only at a null cursor, continuing through empty intermediate pages. They follow
the same collection route, reject malformed/repeated/backwards cursors, and
enforce 1,000-page and 100,000-item budgets. A later-page error propagates after
any rows already yielded; traversal is never restarted automatically. If
`next_after` is null, do not pass it back to request another page.

Box summaries contain `slug`, `name`, `available`. An unavailable but authorized
Box can have `name: nil` and `available: false`; retain that handle without
assuming its content loaded. Counts, descriptions, ownership and permissions
are absent from the Box envelope. Zettel list rows contain `slug`, `title`,
`snapshot_uid`, `lock_version`. Details are wrapped:

```json
{
  "zettel": {
    "slug": "zExample", "box_slug": "bExample", "title": "Example",
    "content": "# Markdown\n", "metadata": {"tags": ["example"]},
    "snapshot_uid": "00000000-0000-0000-0000-000000000001",
    "lock_version": 0, "archived_at": null, "format_version": 1
  }
}
```

`content` is ordinary Markdown. The gem does not parse frontmatter, synthesize
YAML, or render HTML. Metadata is JSON data with string keys, without reserved
top-level `zettel_box` or `_zettel_box` keys. Writes replace metadata entirely.
The gem sends authored strings unchanged; the server normalizes CRLF/CR to LF
and performs authoritative content and permission validation.

`client.identity` explicitly fetches the unwrapped `zettel-box/remote-identity`
version 1 document: `installation_uid`, human `actor` and user-scope `credential`
with boolean `read_only`. This requires a broad human credential. A scoped or
agent token can return 403/`identity_scope` while retaining useful content access.
No client probes identity automatically.

## Creation and full document saves

Creation requires a caller-supplied lowercase operation UUID:

```ruby
require "securerandom"
created = client.zettels.create(
  title: "New Zettel", content: "# Hello\n", metadata: {"tags" => ["example"]},
  operation_uid: SecureRandom.uuid
).fetch("result")
# content defaults to "", metadata to {}, format_version to integer 1.
```

Updates require the **complete** `title`, `content` and `metadata`, an operation
UUID, an integer expected lock version, and a caller-held editing lease. Retain
the fields you are not editing. The gem performs no implicit read/merge/save.

This full example releases its lease on success or failure and keeps cleanup
errors from masking a write/conflict error:

```ruby
require "securerandom"
require "zettel_box"

client = ZettelBox::Client.new(
  base_url: ENV.fetch("ZETTEL_BOX_BASE_URL"),
  token: ENV.fetch("ZETTEL_BOX_API_TOKEN"),
  box_slug: ENV.fetch("ZETTEL_BOX_BOX_SLUG")
)

slug = "zExample"
lease = client.zettels.acquire_lease(slug: slug).fetch("result")
save_inputs = nil
begin
  document = client.zettels.find(slug: slug).fetch("zettel")
  save_inputs = {
    slug: slug,
    title: "Updated title",
    content: document.fetch("content"),
    metadata: document.fetch("metadata"),
    format_version: document.fetch("format_version"),
    expected_lock_version: document.fetch("lock_version"),
    lease_token: lease.fetch("token"),
    generation: lease.fetch("generation"),
    operation_uid: SecureRandom.uuid
  }
  saved = client.zettels.update(**save_inputs).fetch("result")
  # Keep saved["lock_version"] for the next distinct operation.
rescue ZettelBox::ConflictError
  # Keep your draft/save_inputs privately. Resolve the reported conflict explicitly;
  # do not overwrite it, force-release a lease or retry against a freshly read version.
  raise
rescue ZettelBox::TransportError
  # The save may have committed. Keep this exact operation/input set privately.
  # A deliberate retry uses client.zettels.update(**save_inputs), unchanged.
  raise
ensure
  original_error = $!
  begin
    client.zettels.release_lease(
      slug: slug, lease_token: lease.fetch("token"), generation: lease.fetch("generation")
    )
  rescue StandardError
    warn "Lease cleanup failed; the lease will expire."
    raise unless original_error
  end
end
```

Keep drafts, operation inputs and editing secrets privately; this wrapper does
not persist them. After an uncertain result, deliberately retry the **same logical
mutation with the same UUID and original inputs**, including the original expected
version. An accepted operation replays its receipt; a changed payload using the
same UUID conflicts. Cleanup might already have released the lease: an accepted
operation can still replay its receipt; an unaccepted save may instead conflict
and needs explicit resolution. A `ServerError` or malformed successful receipt
can also leave a write outcome uncertain. No POST/DELETE is retried automatically.

Zettel writes return receipts, not documents:

```json
{"result":{"status":"saved","snapshot_uid":"00000000-0000-0000-0000-000000000002","lock_version":1,"zettel_slug":"zExample"}}
```

Statuses currently include `created`, `saved`, `restored`, `noop`. Use the
returned version for the next distinct operation; a noop or replay need not
increment it. Internal numeric Recording IDs are not part of the protocol.

## Snapshot restoration and archiving

Place restoration inside the lease/cleanup pattern above, using a current lease
and a known snapshot UUID:

```ruby
client.zettels.restore_snapshot(
  slug: "zExample", snapshot_uid: known_snapshot_uid,
  operation_uid: SecureRandom.uuid, expected_lock_version: current_version,
  lease_token: lease.fetch("token"), generation: lease.fetch("generation")
)
# restore is an alias with exactly the same required inputs.
```

After releasing any editing lease, archive/unarchive with the latest successful
receipt's version:

```ruby
archived = client.zettels.archive(
  slug: "zExample", operation_uid: SecureRandom.uuid, expected_lock_version: current_version
).fetch("result")
client.zettels.unarchive(
  slug: "zExample", operation_uid: SecureRandom.uuid,
  expected_lock_version: archived.fetch("lock_version")
)
```

Restoration creates a revision from a known snapshot UUID. It is not trash
recovery, and there is no API snapshot-history listing. Archive retains readable
content and sets `archived_at`; unarchive explicitly before editing. Archive
transitions acquire a temporary server lease: any live editor, including your
own existing lease, can block them. The gem never releases it implicitly.
Archive versions can change without a new content snapshot.

## Editing leases

```ruby
lease = client.zettels.acquire_lease(slug: "zExample").fetch("result")
client.zettels.renew_lease(slug: "zExample", lease_token: lease.fetch("token"), generation: lease.fetch("generation"))
client.zettels.release_lease(slug: "zExample", lease_token: lease.fetch("token"), generation: lease.fetch("generation"))
# Explicit recovery only, requiring its own server capability:
client.zettels.force_release_lease(slug: "zExample", reason: "Recover abandoned editor")
```

Acquisition returns `result` with `token`, positive integer `generation` and
epoch `expires_at`, currently 120 seconds ahead. Renewal returns generation and
expiry without reissuing the secret; release/forced release return generation.
The Ruby `lease_token:` keyword maps to JSON `token`, distinct from the bearer
credential. Versions/generations are never coerced from strings. A lease grants
no permission and a second acquisition conflicts even for the same contributor.
Manage its lifetime explicitly; there are no background renewal threads. Forced
release needs a nonblank reason of at most 1,000 characters and is never a fallback.

## Attachments

```ruby
require "digest"
require "securerandom"

operation_uid = SecureRandom.uuid
uploaded = File.open("example.pdf", "rb") do |io|
  client.attachments.upload(
    slug: "zExample", io: io, filename: "example.pdf",
    sha256: Digest::SHA256.file("example.pdf").hexdigest, operation_uid: operation_uid
  )
end
portable_path = uploaded.fetch("path")
# Explicitly add "[File](#{portable_path})" to a later full document save to adopt it.
attachment_uid = portable_path.split("/")[1]
bytes = client.attachments.download(slug: "zExample", attachment_uid: attachment_uid)
```

Uploads use a real multipart file part and return an unwrapped `path` and
`content_type`. The lowercase SHA-256 must match the actual uploaded bytes; the
server enforces its current 25 MiB limit and detects the content type. Uploading
does not save or rewrite the Zettel. Keep the file stable while computing its
checksum and uploading it. The IO is read from its current position and is never
closed by the wrapper. For a deliberate retry, rewind/reopen it and reuse the
same bytes, filename, checksum and operation UUID. Downloads return a binary
String, including empty files; they never parse JSON or choose a local destination.
The portable path is not a public URL. There is no attachment index/delete API.

## Subscriber signups

Submit an email from your backend after your application's confirmation flow
completes:

```ruby
client = ZettelBox::Client.new(
  base_url: ENV.fetch("ZETTEL_BOX_BASE_URL"),
  token: ENV.fetch("ZETTEL_BOX_SUBSCRIBER_TOKEN"),
  box_slug: ENV.fetch("ZETTEL_BOX_BOX_SLUG")
)

response = client.subscribers.create(email: "person@example.test")
response.fetch("result").fetch("accepted") # => true
client.subscribers.create(email: "person@example.test", box_slug: "bOther")
```

Create the recommended credential in **My settings → API credentials**, with
purpose **Create subscribers only**, selecting exactly one Box you own. Keep
the copy-once token on the consuming server. It uses the existing `token:`
option, expires after 90 days and can be revoked. There is no client purpose
option, discovery request or new authentication flow; browser authorization
below does not issue this purpose. An existing writable content credential of
the current owner also works; read-only credentials and ordinary Box writers
cannot create subscribers. Per-call Box overrides still require server authority.

The method makes one authenticated `POST /api/v1/boxes/:box_slug/subscribers`
with only `email`. It sends your original nonblank String unchanged. The server
trims whitespace, lowercases and validates the email, limits its normalized
length to 254 characters, and rejects raw strings over 1,024 bytes. Syntax and
length failures return 400/`invalid_request` (`BadRequestError`), not 422.

New and existing normalized addresses both return HTTP 200 with
`{"result":{"accepted":true}}`. The gem returns that entire envelope with
string keys, preserving additional fields. Acceptance does not reveal whether
a row was created. There is no subscriber ID, email, timestamp, operation UUID,
lease, version or content receipt in this contract. Signups grant no content
access and do not update the Box's content timestamp. This resource exposes
only `create`; owners list and permanently delete subscribers in Box Settings.

Client construction and `client.subscribers` make no requests. A signup-only
credential receives concealed 404s for identity, Box and Zettel reads, so
**`bin/test_connection` cannot validate it**. That utility remains a read-only
content check. Do not preflight signup with a content read.

No POST is retried automatically, even with `retries: 2`. After an uncertain
timeout, deliberately repeating the same email/Box request preserves the
existing row's UID and timestamps while it exists. If the owner deletes it,
a later signup can create a new row. Confirmation, delivery, retry scheduling
and user-facing messages belong to your application.

The existing error decoder applies: 401/`unauthorized` for invalid, expired or
revoked credentials; 404/`not_found` for wrong scope or insufficient current
authority; 429/`rate_limited` for the shared write budget; and
503/`unavailable` for temporary availability failures. Errors retain `status`,
`code` and optional `retry_after`; a Retry-After header is not guaranteed.

Before using a deployed Node, apply Node migration
`20261209010000_add_api_credential_purpose` and Box migration
`20261209010000_create_subscribers` through the normal upgrade workflow.
Opening a Box does not migrate it.

## Client authorization without a credential

```ruby
require "base64"
require "digest"
require "securerandom"

pre_auth = ZettelBox::Client.new(base_url: ENV.fetch("ZETTEL_BOX_BASE_URL"), token: nil)
verifier = SecureRandom.urlsafe_base64(32)
challenge = Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false)
authorization = pre_auth.authorizations.start(device_name: "My Ruby script", challenge: challenge, read_only: true)
id = authorization.fetch("id")
# A human separately visits "#{pre_auth.configuration.base_url}/auth/cli/#{id}"
# in their verified browser. No browser is launched or approved by the gem.
state = pre_auth.authorizations.status(id: id).fetch("status") # One request; no polling loop.
if state == "granted"
  issued = pre_auth.authorizations.exchange(id: id, verifier: verifier)
  authenticated = ZettelBox::Client.new(
    base_url: pre_auth.configuration.base_url, token: issued.fetch("token")
  )
end
```

`start` defaults to the real JSON boolean `true` for `read_only`; only booleans
are accepted. Requests currently expire after five minutes. Status is `pending`,
`granted`, `denied` or `consumed`. All three pre-auth calls omit Authorization,
even when the client has a token. Exchange is one-time and is never automatically
retried, including after a timeout. The gem returns the issued token and boolean
cap without changing an existing client, storing a token, bypassing identity
verification or polling. Keep the verifier and challenge out of logs.

## Errors and retries

Remote errors inherit `ZettelBox::Error` and expose integer `status`, optional
server `code`, safe `message`, optional raw `retry_after` and supplied `details`.
No details hash is invented; `errors` remains a compatibility alias for `details`.

| HTTP status | Exception |
| --- | --- |
| 400 | `BadRequestError` |
| 401 | `AuthenticationError` |
| 403 | `PermissionError` |
| 404 | `NotFoundError` |
| 409 | `ConflictError` |
| 410 | `AuthorizationExpiredError` |
| 413 | `PayloadTooLargeError` |
| 422 | `ValidationError` |
| 429 | `RateLimitError` |
| 5xx | `ServerError` |
| 3xx | `RedirectError`, without following Location |
| Other non-success | `Error`, preserving status/code |

```ruby
begin
  client.zettels.find(slug: "zExample")
rescue ZettelBox::NotFoundError => error
  # Missing content, concealed scope/read-only denial or rejected origin: indistinguishable.
rescue ZettelBox::RateLimitError => error
  # error.retry_after may be nil; wait deliberately before another request.
end
```

400 commonly carries `invalid_request`; 409 retains codes such as `stale_version`,
`stale_lease`, `locked`, `operation_conflict`, `archived`, `stale_generation`.
410 alone does not distinguish expired/unavailable/consumed authorization.
503 can indicate unavailable storage/infrastructure. Empty, string and non-JSON
error bodies retain their HTTP status and never echo arbitrary HTML.
`ReadOnlyError` and `ParameterMissingError` constants remain for source
compatibility but current endpoints do not produce those old distinctions.

Local `ConfigurationError`, `UnsupportedOperationError`, `ProtocolError` and
`TransportError` have no HTTP status. Invalid identifiers/arguments raise local
`ArgumentError`. Successful malformed JSON/envelopes raise `ProtocolError`.
Network, timeout and TLS failures raise `TransportError`, never authentication
errors. There is no response cache, shared store or stale-content fallback.

The default timeout is 30 seconds for opening, reading and writing. `retries`
defaults to **zero** and is the nonnegative maximum number of **additional GET
attempts per individual page/download/status call**. Only transient transport
failures and HTTP 429/502/503/504 qualify. Certificate/TLS failures, other status
codes and malformed successful responses are not retried. Net::HTTP's implicit
retries are disabled. Backoff starts at 0.25 seconds and is capped at 5 seconds.
A valid Retry-After delta/date is respected within 5 seconds; a longer requested
wait returns the HTTP error immediately, allowing the caller to schedule it.
No POST or DELETE is automatically retried.

The current server admits 120 requests per minute per client IP in each shared
read, shared write and attachment scope, with a separate 30/minute pre-auth
scope. Retry-After is optional. Consume only needed pages and avoid aggressive
polling.

## Supported surface and development

The complete route mapping is in [verification.md](docs/verification.md).
Box administration/writes, Zettel deletion/trash recovery, search, history
listing, public sharing, Notes, comments and tasks are outside this API. Old
Box write methods, `zettels.delete`, `search.zettels` and `clear_cache!` fail
locally with `UnsupportedOperationError` and send no request. Unsupported list
filters, cache keywords and old Markdown/YAML write keywords raise argument errors.

```sh
bundle install
bundle exec rake                # Default unit suite; all real networking disabled.
bundle exec rake build          # pkg/zettel-box-ruby-1.1.4.gem
bundle exec ruby bin/test_connection # Opt-in read-only check using the three explicit env vars.
```

The supported test matrix is Ruby 3.0.7 with Bundler 2.5.23/Minitest 5.26.0 and Ruby 4.0.10 with
Bundler 4.1.0/Minitest 5.27.0. Minitest's Ruby requirements prevent one version
from covering both. `bundle install` re-resolves that development dependency and
any incompatible bundled-gem versions when switching Ruby; do not freeze the
development lockfile across those environments. `public_suffix` is limited to
6.x because 7.x requires Ruby 3.2. Runtime dependency resolution remains available
to Ruby 3.0 consumers.

Server compatibility checks include the [disposable HTTP acceptance runner](docs/acceptance.md)
and Rails system tests. Unit stubs do not establish live server compatibility.

## License

[MIT](LICENSE.txt).
