# OTP Verification Failure Budget Moved to PostgreSQL (2026-11-25)

HEAD: `a78de49b62ce2327765fdacb59208c3efc4cbee7`. The worktree had many unrelated uncommitted
changes before this work; results below were taken on that worktree plus this change.

## Change

- New table `client_otp_verification_failures` (OP base app database), migration
  `db/op_base_app_migrate/20261125085304_create_client_otp_verification_failures.rb`.
- `ClientOtpVerificationFailureBudget` replaces `EmailOtpVerificationFailureBudget` and
  `TelephoneOtpVerificationFailureBudget` (Valkey + Lua). Failures are counted by one
  `INSERT ... ON CONFLICT DO UPDATE ... RETURNING failure_count` statement.
- Valkey namespace `otp-verification` and its test cleanup prefix removed.
- `SecurityConsumedJtiPurgeJob` deletes rows whose window has ended.

## Verification

- `bin/rails db:migrate:op_base_app`: migration applied.
- `bin/rails test` on the new budget test, the new concurrency test, the purge job test,
  `test/operations/base_app_email_sign_in_otp_test.rb`,
  `test/operations/base_app_email_registration_otp_test.rb`,
  `test/concurrency/base_app_email_registration_otp_race_test.rb`,
  `test/models/auth_ceremony_session_test.rb`: 54 runs, 0 failures, 0 errors.
- Concurrency: 12 parallel wrong codes on one scope gave 4 `invalid_code`, 8 `locked`, stored
  count 5.
- `bin/rubocop` on changed Ruby files: no offenses.

## Not clean, not caused by this change

- Controller tests under `test/controllers/auth/app/` (telephone registration birthdates/passkeys,
  email registration birthdate boundary) error with `undefined method
  'admitted_auth_ceremony_session_id' for nil` in `AuthAdmissionCurfewGate`, after OTP verification.
  The failure is in admission lookup, not the budget; whether it predates this change was not
  proven by a run without the change.
- `bin/rails db:verify_no_schema_drift` reports drift in every database dump, including ones this
  change does not touch, and the regenerated `db/op_base_app_structure.sql` carries local
  `pg_attver` and check-constraint rendering differences beyond the new table. Rebuilding the dumps
  from a clean database is still required before committing.
