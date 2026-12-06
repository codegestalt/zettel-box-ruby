# API inventory and verification

Reviewed on 6 December 2026:

- Server `/home/rodrigo/code/zettel-box`:
  `ca5191af58093bd0a30b4278702b1be3ceddd26d` (`v1.1.2`). Rechecked routes,
  controllers and relevant domain services; no uncommitted API implementation
  changes were present. The server's unrelated documentation edits were preserved.
- Gem starting revision: `761ba20807d405559320fb09cbc1def4b249782c`.
  Result: package `zettel-box-ruby`, version `0.2.0`; unchanged require path and
  namespace. No commit, push or publication was performed.
- Workspace Zettel.Box references could not be read because their connection
  returned 401. Implementation used the local source and contract checks.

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
| `authorizations.start` | POST `/api/v1/auth/cli_sessions` | Covered; challenge/boolean, no bearer |
| `authorizations.status` | GET `/api/v1/auth/cli_sessions/:id` | Covered; all four states, no bearer |
| `authorizations.exchange` | POST `/api/v1/auth/cli_sessions/:id/exchange` | Covered; verifier, one attempt, no credential mutation |

Box writes, Zettel deletion/trash recovery, search, history listing, attachment
index/delete, sharing, Notes, comments and tasks are not routed API capabilities.
Compatibility stubs fail locally; removed keywords raise argument errors.

## Gem validation

The default Minitest/WebMock suite disables all real network access and has no
catch-all success stub. Exact request expectations cover method, URL, bearer
presence/absence, Content-Type and body. Fixtures use the current server's
envelopes. The multipart test adapter runs Net::HTTP's actual public request
encoder into an in-memory socket because WebMock intercepts before `set_form`
serialization; it does not construct an independent multipart implementation.

Default suite: **69 tests, 914 assertions, zero failures/errors/skips** on
both Ruby **4.0.10** and Ruby **3.0.7**. The minimum-series run uses a disposable
official Ruby container with Bundler 2.5.23 and Minitest 5.26.0, including a
successful package build. The current environment uses Bundler 4.1.0/Minitest 5.27.0.
CI includes both versions. Gemfile explicitly handles Minitest's incompatible
Ruby requirements and pins `public_suffix` to Ruby-3.0-compatible 6.x.
SecureRandom resolves to 0.3.2 on Ruby 3.0 and 0.4.1 on Ruby 4.
CI pins Ubuntu 22.04/24.04 images following the
[setup-ruby platform guidance](https://github.com/ruby/setup-ruby#supported-platforms).

Validation commands:

```sh
bundle exec rake
bundle exec rake build
```

The versioned package is `pkg/zettel-box-ruby-0.2.0.gem`. Source scripts,
documentation links, diff whitespace and package contents are also checked.
The pre-existing tracked `zettel_box-0.1.0.gem` is the historical package, not the
new build. Publishing remains a separate action.

## Awaiting Rodrigo's HTTP verification

**No endpoint has been exercised against a running Node by this implementation
session.** All live gem/server compatibility remains unverified until Rodrigo
runs [the disposable runner](acceptance.md). Its required flows cover creation,
31-Zettel pagination, lease/save/read, operation replay/conflicts, snapshot
restore, upload/adoption/binary download, archive/unarchive and denied read-only
writes. Additional fixture-dependent cases are listed in that guide, including
Box pagination, revocation/membership removal, identity/scope, forced release,
pre-auth approval/exchange and failure/rate-limit conditions.

The server contract checks and installation-probe source were read, not executed.
The handoff's earlier passing server-check counts are historical evidence only;
they are not gem test results from this implementation. Agents did not run Rails
system tests, the acceptance runner or installation support probes.

Rodrigo's remaining commands, from `/home/rodrigo/code/zettel-box`:

```sh
bin/rails test test/system/installation_acceptance_test.rb
bin/rails test test/system/native_passkeys_test.rb -n test_native_api_through_existing_http_client
```

From `/home/rodrigo/code/zettel-box-ruby`, with the documented disposable setup:

```sh
bundle exec ruby script/verify_current_api.rb
```

Before acceptance, recheck the actual Node's server revision and this inventory.
The runner refuses another revision rather than silently expanding its protocol.
