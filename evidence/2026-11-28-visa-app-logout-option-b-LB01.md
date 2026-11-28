# Visa App logout Option B verification

Date: 2026-11-28 (Asia/Tokyo). Access HEAD: `6a891335bb1d9c5b153b29738006c14f45844dce`. Tests ran
against the working tree, including this change and pre-existing uncommitted changes. No commit or
push was made.

## Checks

- `direnv exec . env PARALLEL_WORKERS=1 bin/rails test test/integration/oidc_current_device_logout_test.rb test/services/oidc/end_session_request_test.rb`:
  88 tests and 1,104 assertions passed. Includes matching and foreign hints, signed-out hinted
  refusal, both no-hint outcomes, concurrent-tab request conflict, read-only GET, Base operation
  cancellation and stop, and changed-root refusal.
- `direnv exec . env PARALLEL_WORKERS=1 bin/rails test test/integration/{oidc_logout_realm_acceptance,oidc_logout_enqueue_failure,op_existing_session_logout}_test.rb test/concurrency/oidc_logout_rotation_acceptance_test.rb`:
  12 tests and 214 assertions passed. Includes realm isolation, expired access credentials, stop and
  rotation ordering, and notification enqueue failure.
- `direnv exec . env RAILS_ENV=test PARALLEL_WORKERS=1 PLAYWRIGHT_CLI_EXECUTABLE_PATH=./node_modules/.bin/playwright PLAYWRIGHT_CHROMIUM_EXECUTABLE=/usr/bin/google-chrome bin/rails test test/system/visa_app_cross_site_logout_test.rb`:
  4 tests and 63 assertions passed. Chrome 158.0.8127.88, Playwright 1.65.1.
- `bin/rubocop --cache false` on the two logout concerns, protocol request service, integration
  test, and system test: five files, no offenses. `git diff --check` passed.

## Browser observations

- A cross-site anchor navigation to the real Visa App Rails endpoint over loopback TLS reached the
  confirmation form with no Strict root cookie and no authority stop. The form included the Rails
  authenticity token.
- The same-origin confirmation POST sent the Strict root cookie when installed. A matching hint and
  an unhinted signed-in confirmation stopped the current root. A hint for another device returned
  403 and stopped neither root. A signed-out, unhinted confirmation returned without stopping
  authority.
- The successful cases followed the actual Visa-issued, signature-checked Jump ticket to the
  registered RP return URI with the original OIDC state. Test DNS mapped each browser origin,
  including Jump and the registered RP, to a loopback TLS fixture in the final run. This did not
  validate the deployed Jump or external RP services.

## Scope and remaining limits

- ORG cross-site behavior, deployed services, and OIDF plans F1-F2 were not part of acceptance.
  SameSite settings and the CSRF, PAR, DPoP, and client-authentication controls were not changed.
- Existing authority-stop scope was preserved. The regression suite observes an individual current
  root stop and its affected grants, not revocation of every historical root and the device row. The
  broader device-wide wording in the pre-existing logout documents was not implemented here.
- Pending requests use a cookie-backed session. Conflict checks protect the payload present on a
  request, not independent requests that arrive concurrently with the same pre-update cookie.
