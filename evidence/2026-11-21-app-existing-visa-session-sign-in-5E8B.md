# Base App sign-in with an existing Visa session

## Revisions

- Access `53c64f66594d418532a16b1b37ca91b8361a9921`
- Governance `144a7585555eaeae9410c65e925c713609ccc910`

The development applications ran from their working trees. Both also contained unrelated local
changes. The two commits above contain the admission change and its regression tests.

## Chromium on the development environment

A dedicated development account with a Chromium virtual WebAuthn credential signed in from Base App.
A second sign-in used the same browser context and removed only Base's RP session Cookie, retaining
Visa's access Cookie. The browser checked for Cookie presence without recording values. The second
sign-in used App's existing Visa session and completed through the following steps.

| Observed step                                        | Status                       |
| ---------------------------------------------------- | ---------------------------- |
| Visa `POST /oauth/par`                               | 201                          |
| Visa `GET /oauth/authorize`                          | 303                          |
| Visa ceremony confirmation after returning from Auth | 303                          |
| Auth admission redemption and sign-in screen         | 303, then 200                |
| Auth passkey verification                            | 303                          |
| Visa `GET /oidc/result`                              | 303                          |
| Visa `POST /oauth/token`                             | 400 followed by 200 on retry |
| Base `GET /oidc/callback`                            | 303 to the dashboard path    |
| Base protected dashboard after redirects             | 200                          |

Governance recorded two successful signed `admission_account_status` lookups on the existing
`POST /api/v0/client-authentication-proof` path during the second flow. These were in addition to
the passkey credential lookup and commit. The browser confirmed that Base issued its RP session
Cookie and that a subsequent request still reached the protected dashboard. The earlier browser
attempt that ended in cancellation is separate from this successful run.

## Automated checks

- Access
  `bin/rails test test/controllers/visa/oauth_pushed_authorization_requests_controller_test.rb -n '/existing_Visa_App_root/'`
  passed with 4 tests and 14 assertions. It covers current and stale authentication epochs, inactive
  accounts and unavailable Governance.
- Access's full PAR controller test file ran 20 tests and 258 assertions with one failure and no
  errors. The unchanged passkey-exchange assertion expects refresh token omission, while App
  confidential refresh issuance was already enabled by `b6605615a`.
- Governance
  `bin/rails test test/controllers/base/app/api/v0/client_authentication_proofs_controller_test.rb`
  passed with 12 tests and 140 assertions. It covers a signed eligibility response, its request
  binding, an updated authentication epoch and an unknown account.
- Access `bin/rubocop` on the five changed Ruby paths passed. Governance `bin/rubocop --stdin`
  passed on the five committed file versions. Lint against the mixed Governance working tree
  reported 11 offenses outside this change.

## Follow-up PAR test correction

On Access `06d5bc68dc107471f4a7df3c38135a12ede3cbf4` with the test correction applied, the Base App
passkey code exchange asserted that the DPoP response includes a refresh token and a positive
`refresh_token_expires_in`. This matches the issuance policy already enabled by `b6605615a`. The
follow-up changed the test expectation only.

- `bin/rails test test/controllers/visa/oauth_pushed_authorization_requests_controller_test.rb`
  passed with 20 tests, 267 assertions, zero failures, zero errors, and zero skips.
- `bin/rubocop test/controllers/visa/oauth_pushed_authorization_requests_controller_test.rb` passed
  with zero offenses.

## Back and Forward in the owner browser

The development working trees had unrelated local edits. The final refusal ran from Access
`cfd73d6dc5c86da417c2260b0b09757053886da2` and Governance
`53ddd6f4cbcb73f84350728ea12976749c2b6d3e`.

- Initial check with the earlier implementation. Auth rendered the ended page with a return link. An
  isolated Chromium trial followed the link through Jump, then Base rejected the return to
  `/dashboard` with HTTP 400 and reason `invalid_claim`. The Base receive policy does not permit
  this Auth App to dashboard edge.
- The owner selected a read-only plain-text refusal and normal browser history. The link and its
  Jump issuance were removed from Access. The Base receive policy was left unchanged.
- The owner signed in with a passkey and reached the protected dashboard. One Back step first
  revisited Visa's completed session-selection page, which rejected the consumed request with 400.
  Selecting the older Auth passkey page returned 410. The owner saw the plain-text refusal and
  reported that Forward returned to the dashboard. Governance logged the dashboard responding
  with 200. There was no new authorization-code callback on the return.
- The development endpoint independently returned 410 with `text/plain` and exactly
  `この操作はできません` (Japanese user-facing copy). The refusal contains no link, form or
  redirect.
- The Access test run covered 40 tests and 520 assertions with no failures or errors. It exercised
  stale App forms against another valid admission and rejected old Google and Apple callbacks
  without consuming the newer state. RuboCop, ERB lint and the ERB compilation hook passed.
- A separate Chromium trial used two pages in the same browser context and sent no credentials. It
  opened passkey on one admission, cancelled that admission, and started a second one. Opening the
  retained passkey URL from the cancelled admission in the other tab returned HTTP 410, the expected
  plain text and zero interactive elements. The new tab subsequently obtained its passkey challenge
  with HTTP 200. The Access log showed these requests in that order. The owner's separate second-tab
  activity could not be attributed to individual tabs from the server log alone.
- The development HTTP responses for Auth's expired passkey request and Visa's refused
  session-selection request both sent `Cache-Control: private, no-store`. The old URLs remained
  accessible through browser history. Server-side admission checks rejected them.

## Follow-up after enabling restoration checks

Development ran the Access history change from `ab27388e6fb5be0d3d0eb43dbbd14c31336a7cc0`, then the
Visa resolution fix from `3b5ec782eae393731d64ca075d76b32485af171e`. Governance was at
`6334a626f77e1a92e603d346334425748a105eeb`. Both trees contained unrelated local edits.

- The first browser attempt reached Visa's session selection and failed with `NoMethodError`. The
  history check called `updated_at` on `ClientOidcSessionResolution`, whose table has no such
  column. The fix uses the existing result generation and expiry. The regression test creates a real
  resolution row and verifies that the fingerprint is available while pending and disappears after
  cancellation.
- In the retries with a recorded submission, Auth accepted passkey verification with 303. Visa's
  result step returned 303 to the Base callback with `access_denied`. Base sent the browser to
  `/sign/interruption`, and no token exchange or authenticated dashboard followed.
- A read-only database check found three active Visa sessions for the account and an unexpired
  selection belonging to the original failed attempt. The later authorizations had no selection of
  their own. At 07:10 JST the original selection was due to expire at 07:20:05 JST. The original
  selection page was not observed reopening successfully in the request logs.
- The expired Auth page returned 410 on a regular GET, and a separate read-only Auth HEAD probe
  returned 410 with `Cache-Control: private, no-store`. The owner-browser Back and Forward check
  from a newly authenticated dashboard and its two-tab follow-up remain unverified in this run.
- The Access regression, resolution-controller and Auth history tests ran together using
  `bin/rails test test/values/browser_ceremony_history_value_test.rb test/controllers/visa/app/sign/in/resolutions_controller_test.rb test/controllers/auth/app/app_sign_in_history_test.rb`.
  All 8 tests and 120 assertions passed, including the existing separate-admission test. RuboCop
  reported no offenses in the two changed Ruby files.
