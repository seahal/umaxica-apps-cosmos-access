# Test health and coverage pass (2026-12-02)

HEAD: `77701492ce349917d961d744925643fc428fc4b0`, with a large uncommitted working tree (Step-Up,
OTP, Base sign-in and Option B logout work in progress). Nothing below was committed.

## Commands

- `COVERAGE=true direnv exec . bin/rails test` (system tests excluded; 12 workers)
- `PARALLEL_WORKERS=1 direnv exec . bin/rails test <28 fixture-free non-transactional files> --seed N`
  on freshly recreated worker databases, seeds 11, 33, 44, 55
- `direnv exec . bun run test:unit:coverage`, `bun run lint`, `bun run format:check`
- `direnv exec . bin/rubocop`

## Observations

| Run | Runs | Failures | Errors | Line | Branch | Method |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Start of day | 6285 | 40 | 4582 | 66.90% | 25.35% | 45.59% |
| After reference fixtures | 6285 | 96 | 34 | 93.96% | 65.83% | 92.85% |
| End of day | 6309 | 64 | 7 | 94.25% | 66.35% | 93.34% |

Vitest: 70 tests pass; lines 81.5% -> 83.73%, branches 74.43% -> 76.28%; thresholds now enforced.
RuboCop: no offenses. Lint errors remain only in the untracked `scripts/registration-e2e/`.

## Changes verified

- Reference-table fixtures added; `test/models/reference_record_fixture_completeness_test.rb` fails
  when a fixture file is removed (checked by deleting `client_step_up_context_states.yml`).
- `ApplicationRecord.insert_missing_fixed_ids!` now fills NOT NULL timestamps when a reference model
  disables `record_timestamps`; the new test fails without the fix.
- Fixture-free non-transactional test classes install reference ids in `setup`; all four seeds pass
  on clean worker databases.
- CI coverage step uses `bin/rails test` (it loaded `test/system`, which needs `PARALLEL_WORKERS=1`).

## Remaining failures (71), all needing an owner decision

- Option B logout redesign: `op_browser_session_request_test` (19), `oidc_current_device_logout_test`
  (14), cross-surface logout (4), `op_existing_session_logout_test`, `op_browser_refresh_*` (3),
  `visa/authentication_session_reset_test` (3). GET `/oidc/logout` no longer resolves or rotates the
  browser credential, so these GET-probe assertions no longer describe the design.
- Security and architecture guards against the new Auth sign screens: forbidden patterns, redirect
  targets, WebAuthn host, controller inheritance, sign entry classification, public entrypoint
  inventory, default no-store roots, org emergency access, object placement, layout titles. The
  guard rules require an implementation fix or a reviewed contract change.
- Newly enabled ceremonies against "unavailable" contracts: `ceremony_unavailable_test` (6), route
  contract (2), passkey CSP (2), OIDC handoff reset (2), Apple registration start (1).

## Gaps

- `db/op_base_app_structure.sql` and `db/op_base_org_structure.sql` lack 12 migrations (for example
  `client_otp_verification_failures`). A dump from the development database also changes persistence
  and `pg_attver` lines, so it was not applied.
- The base test databases hold no reference rows even though `db:test:prepare` migrates them; the
  cause was not found.
