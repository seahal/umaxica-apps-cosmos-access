# Base App same-parent switch browser verification

- Date: 2026-11-22
- Starting revisions: Access `eda79a9a2`, Governance `264e85520`
- Environment: local development, Chromium with Playwright and an isolated development account
  using a virtual platform authenticator. No feature flags were changed.

| Check | Result |
| --- | --- |
| Sign In to Sign Up | One click. Auth POST and Visa GET returned 303. Auth `/sign/up` returned 200. |
| Sign Up to Sign In | One click. Auth POST and Visa GET returned 303. Auth `/sign/in` returned 200. |
| Authorization continuity | One authorization reference across both switches. Zero Base requests during the switches. Rails tests verified the original parent and its PAR context. |
| Base sign-in completion | Passkey verification 303, Visa result 303, Base callback 303 to `/dashboard`. The authenticated dashboard returned 200 and the Base session cookie was present. |
| Browser Back and Forward | The stale selection returned 400. Forward restored the current selection, from which passkey sign-in completed. |
| Same parent in two tabs | Two distinct handoffs from the same selection were sent to Visa concurrently. One returned 303 and reached Sign Up with 200. The other returned 400. |

## Automated checks

- Access: `bin/rails test test/controllers/auth/app/sign/toggles_controller_test.rb test/controllers/visa/app/oidc/toggles_controller_test.rb test/controllers/visa/oauth_pushed_authorization_requests_controller_test.rb`
  — 39 tests, 666 assertions, zero failures, errors, or skips.
- Governance: `bin/rails test test/integration/base_fapi_browser_entry_test.rb test/operations/base_fapi_login_start_operation_test.rb test/adapters/base_fapi_visa_client_test.rb`
  — 22 tests, 333 assertions, zero failures, errors, or skips.
- Scoped `bin/rubocop`: Access 8 files, Governance 5 files, zero offenses.
- Chromium navigation with the real development services was verified after the Governance cleanup.
  Sign-up selection was checked as a switch destination. Account creation was outside this change.
