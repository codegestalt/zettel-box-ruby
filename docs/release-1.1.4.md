# 1.1.4 release preparation — 9 December 2026

This release adopts the main application's version sequence and targets
Zettel.Box 1.1.4. The previous released gem was 0.2.0; the prepared 0.3.0 was
renumbered before publication. Matching version numbers identify the intended
application/gem pairing, while the API inventory and tests establish compatibility.

Adds `client.subscribers.create(email:, box_slug: nil)` for backend signups
after an application's own confirmation flow. The method sends one authenticated
POST and returns the complete accepted envelope. It does not read content first,
normalize email locally, acquire a lease or retry a POST. Existing error classes
and transport behavior apply; no runtime dependency was added.

Only `nil` now selects the configured default Box. An explicit `false` Box
selector raises `ArgumentError` instead of silently targeting the default;
this validation fix applies to all Box-scoped resources.

Setup, credential restrictions, retries and migration requirements are in the
[README](../README.md#subscriber-signups). The
[verification record](verification.md) identifies the server's reviewed
implementation. The updated HTTP runner checks its revision and
source fingerprint; the earlier `v1.1.2` baseline does not cover Subscribers.

## Validation

- Focused gem suite: 16 tests, 185 assertions.
- Full gem suite: 87 tests, 1,105 assertions on Ruby 4.0.10 and Ruby 3.0.7.
- Built package: `pkg/zettel-box-ruby-1.1.4.gem` on both Ruby versions.
- Real Rails routes with the built gem, actual scoped signup credentials and
  disposable storage: 26 tests, 202 assertions, including existing API tests.
- All reported tests passed without failures, errors or skips. HTTP/TLS,
  deployed migrations and Rails system checks remain unverified in this session.

The Rails check used an isolated server copy and the unpacked build. The shared
application's `v0.2.0` tag/lockfile and its standard-library example are unchanged.
The opt-in test source is retained in
[script/subscribers_compatibility_test.rb](../script/subscribers_compatibility_test.rb).
To repeat it from an isolated server copy selecting the new gem, set
`RAILS_ENV=test`, `RACK_ENV=test`, `ZETTEL_BOX_TEST_DATA` and `ZETTEL_BOX_DATA`
to a new disposable installation, and `SKIP_JS_BUILD=1`, `SKIP_CSS_BUILD=1`:

```sh
bin/rails test /path/to/zettel-box-ruby/script/subscribers_compatibility_test.rb test/api test/integration/api/subscribers_test.rb
```

## Separate follow-up actions

Source release tag: `v1.1.4`. Applications can install this tag directly from
GitHub using the [documented Gemfile entry](../README.md#installation-and-node-selection).
A GitHub Release page and RubyGems publication are optional separate actions.
The validation above was completed before committing and tagging.
After pushing the tag, update the application's gem pin and lockfile, incorporate the
Subscribers coverage into `test/api`, update its published Ruby example and run
`bin/rails test test/api test/integration/api/subscribers_test.rb` with disposable
storage. Apply both server migrations before deployed acceptance, following the
[HTTP acceptance guide](acceptance.md). Rodrigo runs the system checks listed
in the [verification record](verification.md#awaiting-rodrigos-http-verification).
