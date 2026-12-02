# Security hardening delivery evidence

Date: 2026-12-01
HEAD: `77701492ce349917d961d744925643fc428fc4b0`

## Scope and working-tree state

This checkout already contains a broad set of uncommitted work. The requested change areas in that working tree include OTP resend accounting and cooldown behavior, OAuth authorization rate limiting, credential verification locking, social link rate limiting, Visa App root-session reuse, sign-up terminal cleanup and retention, Org OIDC session capacity, and Visa Org RP-initiated logout. Relevant implementation, migration, tests, ADRs, backlog files and transition documentation remain uncommitted; unrelated pre-existing edits were preserved.

The sign-up terminal cleanup backlog records items 1–2 as implemented and item 3 as investigated with its job attribution corrected. `RetentionPurgeJob` does not read `ChronicleRetentionPolicy`; available exception frames point to the Step-Up delivery lookup. Its required `security` and `compliance` rows are migration-owned and seed-replayed. The retained logs do not reproduce the reported count or event-type split. The separate `ephemeral` and `permanent` retention durations remain explicitly undecided, so no unapproved durations or reference rows were invented.

## Verification

- OTP, resend, cooldown, verification-failure, delivery, rate-limit, secret verification and social
  link regression command passed: 141 runs, 3,430 assertions, 0 failures, 0 errors, 0 skips. It
  included `test/models/client_otp_resend_limit_test.rb`,
  `test/concurrency/client_otp_resend_limit_race_test.rb`, the App sign-in / sign-up / telephone
  registration and first-enrollment controllers, Step-Up controllers, OTP operations and delivery
  guards, `test/services/sign_secret_verify_test.rb`,
  `test/controllers/concerns/rate_limit_test.rb`,
  `test/integration/oidc_endpoint_rate_limit_test.rb`, and
  `test/integration/settings_social_link_browser_test.rb`.
- Combined Visa authorization, cross-site result, sign-up terminal cleanup / purge, Org session
  capacity and race, and Visa Org logout command passed: 197 runs, 2,850 assertions, 0 failures,
  0 errors, 0 skips. It included `test/controllers/visa/oauth_pushed_authorization_requests_controller_test.rb`,
  `test/controllers/visa/app/oidc/results_controller_test.rb`,
  `test/integration/visa_authorization_start_boundary_test.rb`, `test/integration/visa_roots_test.rb`,
  `test/jobs/sign_up_expiry_job_test.rb`, `test/models/sign_up_flow_admission_ownership_test.rb`,
  `test/jobs/retention_purge_job_test.rb`,
  `test/services/visa/app/oidc_authorization_result_finalizer_test.rb`,
  `test/concurrency/oidc_org_session_limit_race_test.rb`,
  `test/integration/visa_org_logout_option_b_test.rb`,
  `test/integration/oidc_logout_unbound_retry_test.rb`, and the OTP resend model/race tests.
- A focused interactive Visa reuse, root-admission proof and authenticated passkey / Google return
  subset also passed: 9 runs, 196 assertions, 0 failures, 0 errors, 0 skips. These tests are included
  in the combined Visa run above.
- After the final formatting pass, the full Visa PAR authorization controller and Org advisory-lock
  race test passed again: 57 runs, 970 assertions, 0 failures, 0 errors, 0 skips.
- Sign-up flow lifecycle, Chronicle policy reference and retention job tests passed: 23 runs, 84
  assertions, 0 failures, 0 errors, 0 skips. The stale assertion about the local Auth admission
  transition was clarified: the admitted binding may start the contact phase, while reconciliation
  and an invalid direct jump to completion remain refused.
- `direnv exec . bin/rubocop` — passed: 2,221 files inspected, no offenses.
- `direnv exec . bundle exec erb_lint --lint-all` — passed: 1,029 files, no errors.
- `git diff --check` — passed.

Rails tests used an isolated disposable PostgreSQL 18.7 cluster at
`/tmp/codex-otp-visa-org-pgdata-R9Q4` and the repository's test databases. No development database
was reset or modified. PostgreSQL reported the pre-existing system collation version mismatch
(2.36 stored, 2.43 available); it did not fail test setup or assertions.

The temporary PostgreSQL and Valkey test processes were stopped after verification. The existing
`fakecloud` container was stopped during an earlier Podman runtime operation; `podman start fakecloud`
could not restore it because Podman reports an invalid internal status and a missing pause process.
No volumes were removed. Restoring it requires recovery of the local Podman runtime; that broader
container-state operation was not retried.

## Additional inspected boundaries

- Interactive Visa root reuse requires an authentication transaction with omitted `prompt`, an eligible Base FAPI parent and an allowed client/scope. Root usability also checks status, expiry, device binding, authentication context and `max_age`; ineligible requests continue to the Auth ceremony.
- A cross-site Visa result request with a hidden root returns the same-origin continuation page successfully; the follow-up same-origin request is then rejected if the browser binding is still missing.
- The `RetentionPurgeJob` normal-execution regression passes. Its explicit retained-model path does not look up `ChronicleRetentionPolicy`. Available exception frames identify `StepUpAuditDeliveryJob#persist_chronicle!` as a direct lookup caller; Step-Up actions map only to the migration-owned `security` and `compliance` rows, and the seed replays both. The retained log timestamps are UTC, so matching 2026-11-29 entries fall on 2026-11-30 JST. Their event-type payloads do not permit reproducing the reported count or per-action split. `ephemeral` and `permanent` remain undecided as a separate retention-policy question; no rows were invented for them.
