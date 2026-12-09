# API inventory and verification

Reviewed on 9 December 2026 for gem **1.1.4**:

- Gem starting revision: `76ab1ba917d1995fba69c9eabff8730eb741428a` (`v0.2.0`).
  Package name, require path, Ruby 3.0 minimum and runtime dependencies are unchanged.
- Server `/home/rodrigo/code/zettel-box`: HEAD
  `3fa79db32d4cb51741b09a5f7ea4befeee03182f`, targeting application **1.1.4**.
  Subscribers is now committed in `fae61a52`; its sources match the earlier
  reviewed working tree byte for byte. The API boundary,
  route, controller, credential model/service, permissions, Box storage and both
  migrations were reviewed against the handoff and exercised as described below.
- The relevant working-tree sources have SHA-256 fingerprint
  `41f6a82414800c9f880d01ac3a6caab376cd6eb423ae7caf043a384231c7eb56`.
  [server_contract.rb](../script/server_contract.rb) lists the files and computes
  this fingerprint. It matched the shared source and the isolated test copy.
  The HTTP runner requires both this fingerprint and the full revision as
  operator attestations; neither is inferred from the remote API.
- Gem release numbering now follows the application. The unpublished 0.3.0
  preparation was renumbered to 1.1.4; this does not broaden the supported API.
- The previous `ca5191af` (`v1.1.2`) review is historical content-API evidence,
  **not Subscribers acceptance**. The runner now refuses that revision.
- The designated project-guidance Box was unavailable through the connected
  tools. This review used local implementation and tests.
- The shared application pin and source were not changed by this gem work.
  Its `v0.2.0` pin cannot call `subscribers`. The verification below preceded
  the gem commit/tag; package publication remains a separate action.

## Routed operations

`B` = `/api/v1/boxes/:box_slug`; `Z` = `B/zettels/:slug`. This inventory is based
on `config/routes/api.rb` and `config/routes/api/v1/{node,box,auth}.rb`, checked
against their controllers and domain calls. No routes were added to the server.

| Ruby entry point | HTTP route | Unit contract |
| --- | --- | --- |
| `identity` | GET `/api/v1/me/identity` | Covered; explicit request only |
| `boxes.list`, `boxes.each` | GET `/api/v1/boxes` | Covered; wrapped page/cursor, unavailable summaries |
| No additional Ruby alias needed | GET `/api/v1/me/boxes` | Server alias checked in routes/controller |
| `boxes.find` | GET `B` | Covered; `box` envelope |
| `zettels.list`, `zettels.each` | GET `B/zettels` | Covered; single page, lazy traversal/budgets |
| `zettels.find` | GET `Z` | Covered; `zettel` envelope, Markdown/metadata/revisions |
| `zettels.create` | POST `B/zettels` | Covered; top-level authored state and operation UUID |
| `zettels.update` | POST `Z` | Covered; full authored state, lease/version/operation |
| `zettels.restore_snapshot`, `restore` | POST `Z/restore` | Covered; snapshot restore, never undelete |
| `zettels.archive` | POST `Z/archive` | Covered; operation/version without a caller lease |
| `zettels.unarchive` | DELETE `Z/archive` | Covered; JSON request body |
| `zettels.acquire_lease` | POST `Z/lease` | Covered; empty object, token/generation/expiry |
| `zettels.renew_lease` | POST `Z/lease/renew` | Covered; generation/expiry response |
| `zettels.release_lease` | POST `Z/lease/release` | Covered; generation response |
| `zettels.force_release_lease` | POST `Z/lease/force-release` | Covered; explicit validated reason |
| `attachments.upload` | POST `Z/attachments` | Covered; actual Net::HTTP multipart wire encoding |
| `attachments.download` | GET `Z/attachments/:attachment_uid` | Covered; binary/empty bytes and HTTP errors |
| `subscribers.create` | POST `B/subscribers` | Covered; unchanged email only, accepted envelope, no preflight or POST retries |
| `authorizations.start` | POST `/api/v1/auth/cli_sessions` | Covered; challenge/boolean, no bearer |
| `authorizations.status` | GET `/api/v1/auth/cli_sessions/:id` | Covered; all four states, no bearer |
| `authorizations.exchange` | POST `/api/v1/auth/cli_sessions/:id/exchange` | Covered; verifier, one attempt, no credential mutation |

Box writes, Zettel deletion/trash recovery, search, history listing, attachment
index/delete, sharing, Notes, comments and tasks are not routed API capabilities.
Subscriber listing and deletion are owner browser operations, not gem API methods.
Compatibility stubs fail locally; removed keywords raise argument errors.

## Gem validation

The default Minitest/WebMock suite disables all real network access and has no
catch-all success stub. Exact request expectations cover method, URL, bearer
presence/absence, Content-Type and body. Fixtures use the current server's
envelopes. The multipart test adapter runs Net::HTTP's actual public request
encoder into an in-memory socket because WebMock intercepts before `set_form`
serialization; it does not construct an independent multipart implementation.

Focused Subscribers suite: **16 tests, 185 assertions**, zero failures/errors/skips.
Full suite and package build were checked on Ruby **4.0.10** with Bundler
4.1.0/Minitest 5.27.0 and in a disposable official Ruby **3.0.7** container with
Bundler 2.5.23/Minitest 5.26.0. Final counts are recorded in the release notes.
The Ruby matrix and dependency constraints are unchanged. Contrary to the prior
record, this checkout contains no tracked CI workflow; these are local runs.

```sh
bundle exec ruby -Itest test/subscribers_test.rb
bundle exec rake test
bundle exec rake build
```

The versioned package is `pkg/zettel-box-ruby-1.1.4.gem`. It includes the new
resource, acceptance scripts and documentation. The tracked
`zettel_box-0.1.0.gem` remains the historical package. Publishing is separate.

## Rails route compatibility

The built 1.1.4 gem was unpacked into a disposable `/tmp` directory. A separate
copy of the server working tree selected that unpacked gem in its own Gemfile
and lockfile; the shared checkout retained its `v0.2.0` pin. Test Node and Box
storage was isolated with `ZETTEL_BOX_TEST_DATA` and `ZETTEL_BOX_DATA` pointing
to that run's temporary data directory. No live installation was used.

[Subscribers compatibility tests](../script/subscribers_compatibility_test.rb)
reuse the server's `ApiGemTestCase::RackTransport` and `SubscriberSetup`. They
issue actual subscriber-purpose credentials with a single Box scope through
`Node::Auth::ApiCredentials.issue`. Every operation under test calls the public
gem; only the socket boundary is replaced. Responses come from real Rails routes.

The new tests plus existing `test/api` and
`test/integration/api/subscribers_test.rb` passed: **26 tests, 202 assertions,
zero failures/errors/skips** on Ruby 4.0.10. They establish normalization,
duplicate preservation of UID and both timestamps, unchanged content timestamp,
persistence after reopen, default/override Box selection, concealed denial of
content reads/writes and other Boxes, 400 syntax errors, read-only denial,
current ownership checks, expiry and revocation. The existing request tests
also cover concurrent uniqueness. WebMock results alone establish none of those
server invariants.

This is Rails route compatibility, not a deployed HTTP/TLS test. It does not
exercise a Node upgrade from an older database. The handoff's earlier full
server-suite counts remain historical; the full server suite was not rerun here.

After gem review/release, separately update the application's gem tag/lockfile,
move the focused compatibility coverage into `test/api`, and replace its
standard-library Subscribers example in `docs/api/guides.yml` with a tested gem
example. Run `bin/rails test test/api test/integration/api/subscribers_test.rb`
with disposable storage. Do not weaken assertions for the old gem.

## Awaiting Rodrigo's HTTP verification

No running Node was contacted and no Rails system test or installation probe
was run. [The disposable HTTP runner](acceptance.md) now includes subscriber
acceptance/repeat requests and credential denials alongside its content flows.
Because the response conceals row details, normalization and UID/timestamp
preservation need the Rails compatibility tests or separate owner inspection;
two equal HTTP envelopes do not prove them.

Before deployed acceptance, apply Node migration
`20261209010000_add_api_credential_purpose` and Box migration
`20261209010000_create_subscribers` through the normal upgrade workflow.
Opening a Box does not migrate it. Use only disposable Boxes and credentials.

From the gem checkout, after the documented setup:

```sh
bundle exec ruby script/verify_current_api.rb
```

Rodrigo's retained system checks, from the server checkout:

```sh
bin/rails test test/system/installation_acceptance_test.rb
bin/rails test test/system/native_passkeys_test.rb -n test_native_api_through_existing_http_client
```

These retained system checks cover the server and bundled client, not the new
Subscribers gem method. They complement the checks above.
