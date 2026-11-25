# Local regression and static-check evidence

- Date: 2026-11-24
- Source revision: `a78de49b6` plus the uncommitted working-tree changes in this checkout.
- Environment: Rails test environment; PostgreSQL 18.7 test catalog; one test worker; project-required
  public host, runtime-role, and test-database settings supplied to the test process.

## Results

- Rails regression command covered:
  - `test/lib/dpop_proof_verifier_test.rb`
  - `test/services/oidc_token_exchange_boundary_test.rb`
  - `test/services/oidc/token_exchange_service_test.rb`
  - `test/services/visa/app/oidc_authorization_result_finalizer_test.rb`
  - `test/operations/op_authority_stop_committer_test.rb`
  - `test/controllers/visa/oauth_token_rate_limit_test.rb`
- Result: 140 runs, 1,003 assertions, 0 failures, 0 errors, 0 skips.
- `bin/rubocop` on all 12 changed Ruby files: 12 inspected, no offenses.
- `ruby -c` on all 12 changed Ruby files: all passed.
- `git diff --check` on the changed implementation and test files: passed.

## Limits

The official OIDF conformance modules, external browser callbacks, production deployment, and
certification were not run. Related backlogs remain open for the unimplemented PAR findings and
official-suite verification.
