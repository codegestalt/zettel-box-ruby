# Migrating to 0.2.0

This release changes the package from `zettel_box` to **`zettel-box-ruby`** at
Rodrigo's request. Replace the Gemfile entry and regenerate your application's
lockfile. The require path stays `require "zettel_box"`; the namespace stays
`ZettelBox`. Ruby 3.0 remains supported. No Rails dependency is introduced.

| 0.1 usage | 0.2 replacement |
| --- | --- |
| Implicit `app.zettel.box` | Explicit `base_url:` for your selected Node, or a global default |
| Root or `/api/v1` URL concatenation | Both accepted forms normalize to one API prefix |
| `Authorization: Token` | The gem sends Bearer; the server still accepts Token |
| Unwrapped detail fixture | `boxes.find(...).fetch("box")`, `zettels.find(...).fetch("zettel")` |
| `content_markdown`, `yaml_metadata` writes | `content:` Markdown String and `metadata:` JSON object with string keys |
| Creation without identity | Required caller-supplied lowercase UUID `operation_uid:` |
| Title-only/PATCH update | Full `title:`, `content:`, `metadata:`, operation UUID, integer expected version, `lease_token:`, integer `generation:`; sent as POST |
| `restore(slug:)` undelete | Snapshot restoration requiring `snapshot_uid:` plus operation/version/lease inputs; `restore_snapshot` is preferred |
| Zettel delete | Local unsupported-operation error; choose explicit archive only if retaining readable content is intended |
| Box create/update/delete | Local unsupported-operation error; manage Boxes in the browser |
| `search.zettels` | Local unsupported-operation error; no search API or implicit download-and-search |
| `q`, `type`, `public`, `bookmarked`, `sort`, `order`, `limit` list keywords | Only `after:`; limit local consumption with `each.take(n).to_a` |
| `cache_store`, `cache_ttl`, `skip_cache` | Removed from configuration, constructors and reads; authenticated responses are never cached |
| `clear_cache!` | Local unsupported-operation error explaining cache removal |
| Nominal unused `retries: 3` | Implemented bounded additional GET attempts, default zero; no automatic write retries |
| `.errors` default `{}` | `.details` preserves supplied details, otherwise nil; `.errors` aliases it |
| `ReadOnlyError`/422 `parameter_missing` assumptions | Handle actual status/code, usually concealed 404 denials or 400 `invalid_request` |

Removed keywords raise Ruby argument errors naming the unsupported keyword.
An update missing content or metadata raises locally before a request can erase
them. Do not add an automatic read/merge/save workaround: fetch deliberately,
keep your draft, acquire/manage a lease and submit complete authored state.

Metadata replaces the whole object and cannot contain reserved `zettel_box` or
`_zettel_box` top-level keys. Content is sent without frontmatter/YAML conversion.
The server normalizes line endings and validates content authoritatively.

All mutation methods require your operation UUID; never generate a new one for
an uncertain retry. Retain the original inputs, including expected version, to
replay an accepted receipt. A changed payload under the same operation UUID
conflicts. Receipt statuses include `noop`, so do not assume a version increment.
The [README full-save example](../README.md#creation-and-full-document-saves)
shows conflict handling and lease cleanup that preserves the primary exception.

`Client.configure` and per-instance configuration remain available. Configuration
is captured and immutable per client. To change an existing origin/credential,
construct another client. Explicit `token: nil` overrides a global credential for
pre-auth use. Successful JSON envelopes preserve unknown fields. Redirects and
malformed successful responses now raise explicit errors instead of following
login or silently returning `{}`.

New entry points cover explicit identity, `boxes.each`/`zettels.each`, archive
and unarchive, snapshot restoration, four editing-lease actions, attachment
upload/download, and low-level proof-key client authorization. There is no API
history listing, attachment index/delete or administrative credential operation.
