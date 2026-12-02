# Email OTP cancellation history returns Gone

- Access HEAD: `77701492ce349917d961d744925643fc428fc4b0`.
- Cockpit HEAD: `987bf8f96c19e28f57c9b928bad0dc4e503b77a0`.
- Jump HEAD: `ba58523f7ac80acbeb9cbcfc6a8ed3e9a1f66de5`.
- Verified the local working trees, including the Email OTP controller's
  ended response and the dedicated Chromium cancellation assertion. This
  supersedes the HTTP 422 observation in the earlier C4N8 record.
- `bash scripts/registration-e2e/run.sh ../umaxica-apps-cosmos-cockpit email ../umaxica-apps-edge-jump cancel`
  returned through Visa and the RP callback with `access_denied`. The RP
  interruption page returned 200. Back reached the old OTP URL and received
  410 with no OTP form. Direct navigation to that same signed URL received
  410 with no OTP form, and direct navigation to the sign-up entry received
  410. Cancellation was persisted with no Visa session reference.
- The scenario did not change the existing browser test limits or key guards.
  Chromium's history cache was left available.
- `bin/rails test test/controllers/auth/app/base_app_email_registrations_controller_test.rb test/controllers/auth/app/sign_cancellations_controller_test.rb`
  passed with 13 tests, 156 assertions, and no failures.
- Scoped `bin/rubocop`, Ruby and Node syntax checks, and `git diff --check` passed.
