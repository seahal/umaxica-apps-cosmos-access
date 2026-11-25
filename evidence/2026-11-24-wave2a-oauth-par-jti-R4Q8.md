# Wave 2A OAuth, PAR, and RP access JWT verification

HEAD: `6cf35a3b94c8090c8e4fe6d7996fdff609109315`. The checks use the uncommitted working tree,
including the preceding dead-code and Wave 1 changes. The migrations were applied to the local test
databases only. The report and test findings describe that environment.

## Database

`direnv exec . env RAILS_ENV=test bin/rails db:migrate:op_base_app db:migrate:op_base_org`
applied versions `20261124120000` and `20261124120001`. Reading PostgreSQL initially failed in
the sandbox and succeeded with socket access. Both new tables have a transaction primary key, a
unique non-null grant ID, and realm-local foreign keys. The Rails test database schema dumps were
compared with the tracked structures and only the new migration versions and database objects were
added to the tracked structures. The tracked tables are logged, as for the production schema.

## Runtime

The focused suites ran serially because an earlier combined parallel run encountered missing Org
reference rows and fixture FK failures during setup.

```sh
direnv exec . env PARALLEL_WORKERS=1 bin/rails test \
  test/controllers/visa/oauth_pushed_authorization_requests_controller_test.rb
direnv exec . env PARALLEL_WORKERS=1 bin/rails test test/services/oidc/token_exchange_service_test.rb
direnv exec . env PARALLEL_WORKERS=1 bin/rails test \
  test/services/oidc/org_code_redemption_test.rb \
  test/services/oidc/org_authorization_code_window_test.rb \
  test/services/base_pushed_authorization_consumer_test.rb \
  test/services/oidc_token_revocation_service_coverage_test.rb \
  test/services/oidc_token_revoker_surface_lookup_test.rb \
  test/controllers/visa/oauth_refresh_after_stop_test.rb \
  test/controllers/visa/oauth_introspections_controller_test.rb \
  test/controllers/visa/oauth_revocations_controller_test.rb \
  test/security/invariants/op_authority_stop_single_writer_invariant_test.rb
```

Results, respectively: 38 runs and 674 assertions, 40 runs and 182 assertions, and 59 runs and 938
assertions. No failures, errors, or skips. App and Org cutoff coverage includes one microsecond
before, at, and one microsecond after the cutoff. Org checks the retained root and the newer grant,
and an authenticated Step-Up replay's Chronicle event. The PAR tests read the raw PostgreSQL
Location and check both the bound and foreign browser. The controller suite verifies interactive
and Step-Up navigation in both realms. A test fixture now observes the actual response cookie
deletion and session snapshot and follows the existing PAR bootstrap when the nonce is absent. The reader suites exercise real UserInfo,
Introspection, and Revocation with both JWT generations, including after the grant stops.

## Static checks

- `direnv exec . bundle exec brakeman --quiet --no-pager --exit-on-warn --exit-on-error`:
  zero errors and zero warnings.
- `direnv exec . bin/rails zeitwerk:check`: eager load succeeded. The task printed a
  MessagePack early-load warning.
- `git diff --check`: passed.

The following scoped RuboCop check passed for all 19 Ruby files:

```sh
direnv exec . bin/rubocop \
  app/controllers/concerns/{base_oauth_token_endpoint,oidc_op_endpoint}.rb \
  app/models/{client_oidc_grant_issuance,operator_oidc_grant_issuance,concerns/rp_session}.rb \
  app/operations/oidc_token_revoker.rb app/queries/oidc_token_introspection_query.rb \
  app/services/{base_pushed_authorization_consumer,oidc_authorization_code_redemption_service,oidc_token_exchange_coordinator}.rb \
  db/op_base_{app,org}_migrate/20261124*.rb \
  test/controllers/visa/oauth_{introspections,pushed_authorization_requests,revocations}_controller_test.rb \
  test/controllers/visa/oauth_refresh_after_stop_test.rb \
  test/services/{oidc/org_code_redemption,oidc_token_revoker_surface_lookup,oidc_token_revocation_service_coverage}_test.rb
```

After switching the Step-Up cookie comparison to digests, both end-to-end Step-Up scenarios
passed again (2 runs, 205 assertions, no failures, errors, or skips):

```sh
direnv exec . env PARALLEL_WORKERS=1 bin/rails test \
  test/controllers/visa/oauth_pushed_authorization_requests_controller_test.rb \
  -n '/a_live_(App|Org)_OP_grant_completes/'
```

## Concurrent authorization code exchange follow-up

HEAD remained `6cf35a3b94c8090c8e4fe6d7996fdff609109315`. This follow-up ran against the
uncommitted working tree with the Wave 2A migrations applied to
`test_op_base_app_db` and `test_op_base_org_db`. It added a regression test only.

In each realm, two independent PostgreSQL backends called the public redemption service with
the same code and PKCE verifier and separate valid DPoP proofs and nonces. An observer held the
authorization transaction row lock and used uncached `pg_blocking_pids` queries to confirm that
both workers were blocked before releasing it. The first version of the test observer timed out
while polling through the Rails query cache. The uncached observer passed on both subsequent runs.

Both realms produced exactly one token response and one `invalid_grant` response without tokens.
The successful access token named the sole originating grant, which matched the one stored
issuance record and the only authority stop target. That grant was revoked. The other RP grant
on the same device and the parent browser session stayed usable.

```sh
direnv exec . env PARALLEL_WORKERS=1 bin/rails test test/concurrency/oidc_code_redemption_concurrency_test.rb
direnv exec . bin/rubocop test/concurrency/oidc_code_redemption_concurrency_test.rb
git diff --check
```

Final result: 2 runs, 36 assertions, 0 failures, 0 errors, and 0 skips. RuboCop and the diff
check passed.
