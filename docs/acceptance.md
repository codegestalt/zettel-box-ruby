# Disposable HTTP acceptance (Rodrigo)

`script/verify_current_api.rb` uses this checkout's gem in a separate Ruby process
against an already running disposable Node. Agents do not run it or the server's
installation probes/system tests. No data is reset/imported and no server Ruby
classes, database or filesystem are used by the runner.

1. Start a disposable Node at an explicit address. Recheck its source revision
   and the route inventory in [verification.md](verification.md). The runner
   requires HEAD `3fa79db32d4cb51741b09a5f7ea4befeee03182f`, containing the
   Subscribers implementation for application 1.1.4, with fingerprint
   `41f6a82414800c9f880d01ac3a6caab376cd6eb423ae7caf043a384231c7eb56`.
   Compute it from the source actually running that Node, using
   `ruby script/server_contract.rb /path/to/server-source` from the gem checkout.
   The API has no server-revision endpoint; the environment value is your
   attestation, not an automatic remote revision check. The fingerprint is also
   an operator attestation, not a server capability probe. If either differs, review
   routes/controllers/domain calls and report contract changes before updating
   the inventory and runner contract. Never substitute the expected values for
   a different source tree. Apply Node migration
   `20261209010000_add_api_credential_purpose` and Box migration
   `20261209010000_create_subscribers` through the normal upgrade workflow first;
   opening a Box does not migrate it.
2. In that Node's browser, create a **new, empty dedicated writable Box** and
   issue distinct writable/read-only credentials at `/api-credentials` after
   identity verification. Both must be allowed to read that Box; the writer
   needs create/edit/restore/upload capability. Scoped credentials are fine;
   identity is not probed for these content credentials. Also issue a third,
   distinct credential in **My settings → API credentials**, purpose **Create
   subscribers only**, scoped to exactly this Box owned by the issuer. Do not
   preflight that credential with content reads or `bin/test_connection`.
   Use disposable credentials only.
3. Supply the variables below through your shell/secret manager. Secrets must
   not appear in command arguments, checked-in files or terminal logs. The
   examples name environment variables; they do not read `.env.development`.

| Environment variable | Required value |
| --- | --- |
| `ZETTEL_BOX_DISPOSABLE_TEST` | Exactly `1`, explicit authorization to write disposable test data |
| `ZETTEL_BOX_BASE_URL` | The running disposable Node's origin (or origin ending in `/api/v1`) |
| `ZETTEL_BOX_BOX_SLUG` | New empty dedicated Box |
| `ZETTEL_BOX_API_TOKEN` | Writable credential |
| `ZETTEL_BOX_READ_ONLY_API_TOKEN` | Distinct read-only credential allowed to read that Box |
| `ZETTEL_BOX_SUBSCRIBER_TOKEN` | Distinct subscriber-purpose credential scoped to the same Box |
| `ZETTEL_BOX_SERVER_REVISION` | Full verified server source commit |
| `ZETTEL_BOX_SERVER_CONTRACT_SHA256` | Verified working-tree fingerprint from `script/server_contract.rb` |

From `/home/rodrigo/code/zettel-box-ruby`:

```sh
bundle install
bundle exec ruby script/verify_current_api.rb
```

The runner refuses to mutate a nonempty Box, first verifies both content credentials can
read it and verifies the read-only credential cannot create a Zettel. It creates
31 Zettels, checks the 30+1 pages and lazy traversal, then exercises lease
acquisition/renewal/release, a full save/read round trip, identical operation
replay, changed-payload and stale-version conflicts, restoration from a captured
snapshot UUID, multipart upload, explicit Markdown adoption, exact binary
download, archive and DELETE unarchive. It checks locked and archived-edit
conflicts. Lease cleanup preserves the original failure. Calls are paced, GET
retries are disabled, and no secrets/request payloads are printed.

It then calls `client.subscribers.create` with a mixed-case, padded synthetic
email and repeats with the normalized email. Both must return acceptance. It
checks that the signup credential receives 404 for identity, Box and Zettel
reads and content creation, and that the read-only credential cannot sign up.
These deliberate denial checks happen after signup; they are not a preflight.
Inspect Box Settings → Subscribers as the owner for one normalized
`ruby-acceptance@example.test` row. The HTTP response cannot establish UID or
timestamp preservation; the Rails compatibility test inspects all three fields.

The successful run retains 31 Zettels, one adopted attachment and a subscriber.
Subscriber deletion is available to the owner in Box Settings, not the API.
Failed runs
can retain partial data. There is no reset/delete/Box administration API, so use
another new dedicated Box for another run; manage disposal separately. After an
uncertain write, do not invent a fresh operation UUID to guess its outcome.

Additional HTTP cases need fixtures or manual actions:

- **Subscriber scope and lifecycle:** another Box, owner transfer, expiry and
  revocation; expect 404 for wrong scope/lost ownership and 401 for expired or
  revoked tokens. The Rails compatibility tests cover these with real credentials.
- **Box pagination:** at least 31 permitted Boxes provisioned separately, plus a
  broad-enough credential. The API cannot create Boxes. Use `client.boxes.each`
  and compare against the known fixture IDs; an unavailable Box can remain listed.
- **Revocation/membership removal:** warm a read with a retained client, separately
  revoke its disposable credential or remove its Box membership in the browser,
  then repeat that read. Expect 401 for credential revocation, or concealed 404
  for lost Box access. Neither administrative action has an API wrapper.
- **Identity and scope:** broad human credential for success, scoped/agent
  credentials for 403/`identity_scope`, while authorized content reads still work.
- **Forced release:** a credential with the distinct recovery capability, an
  explicit reason and a deliberately held disposable lease. Never use it as an
  automatic test cleanup fallback.
- **Pre-auth:** human approval in a freshly verified browser at `/auth/cli/:id`,
  followed by the one-time exchange. The runner does not approve or poll.
- **Unavailable storage, empty downloads, 413/422 integrity failures, TLS/redirect
  failures and rate-limit conditions:** additional controlled server/transport
  fixtures. Unit tests cover these shapes; a passing mock is not live acceptance.

From `/home/rodrigo/code/zettel-box`, Rodrigo also runs:

```sh
bin/rails test test/system/installation_acceptance_test.rb
bin/rails test test/system/native_passkeys_test.rb -n test_native_api_through_existing_http_client
```

Those retained tests cover the server and its bundled client, not this external
gem. They complement this runner and cannot replace it. Never invoke their
support probes separately as an agent.
