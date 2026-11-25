# Base App switch before social callback acceptance

- Date: 2026-11-22
- Starting Access revision: `55c80660a`
- Environment: development, Playwright Chromium, actual Google and Apple authorization pages.
  No provider account was used. Feature flags and credentials were left as configured.

| Provider and starting selection | Provider start | Back | Switch | Late callback |
| --- | --- | --- | --- | --- |
| Google Sign In | 303, provider document loaded | 200 | Sign Up 200 | 410 |
| Google Sign Up | 303, provider document loaded | 200 | Sign In 200 | 410 |
| Apple Sign In | 303, provider document loaded | 200 | Sign Up 200 | 410 |
| Apple Sign Up | 303, provider document loaded | 200 | Sign In 200 | 410 |

Each journey used one PAR and made zero Base requests while switching. The late callback
used the original state with a cancellation response in a second browser tab. Reloading
the selected page after the refusal confirmed that the switched admission remained usable.

Scoped Rails tests covered verified Google and Apple callbacks, Switch after provider
dispatch, unchanged authorization and PAR context, both commit orders, and the refusal
without a registration candidate, authentication evidence, or a response cookie when
Switch wins. Provider-success cases used controlled provider and Governance inputs.

- `bin/rails test test/controllers/auth/app/base_app_google_callbacks_controller_test.rb test/controllers/auth/app/sign/toggles_controller_test.rb test/controllers/visa/app/oidc/toggles_controller_test.rb test/lib/base_app_google_registration_oauth_test.rb test/lib/base_app_apple_registration_oauth_test.rb test/integration/app_social_availability_matrix_test.rb test/controllers/visa/oauth_pushed_authorization_requests_controller_test.rb`
  — 57 tests, 870 assertions, zero failures, errors or skips.
- `bin/rubocop` on the seven changed Ruby files — zero offenses.

## Owner-operated provider follow-up

- Date: 2026-11-22, 11:05–11:26 JST. Access `5a9201deb`, Governance `ee7adee90`.
- Source: development request logs from both repositories and read-only Access/Governance
  database checks. The checks matched the Visa parent to the Base attempt using its state
  digest in memory and verified the attempt's session installation. Only outcomes are recorded.

| Owner-operated route | Observed result | Same-parent switch-to-dashboard |
| --- | --- | --- |
| Google Sign In | Provider callback 303, Visa result 303, token exchange 200, Base callback 303, dashboard 200. The Base attempt completed and installed a session. | This completed authorization had zero switched Auth admissions. |
| Apple Sign In | Provider callback 303, Visa result 303, token exchange 200, Base callback 303, dashboard 200. The Base attempt completed and installed a session. | This completed authorization had zero switched Auth admissions. |
| Switch from Sign In to Apple Sign Up | Visa switch 303, Auth Sign Up 200, Apple callback 303. The verified signup candidate and the switched admission had the same Visa parent. | This authorization reached registration confirmation. Base finalization was absent. |

The owner ended browser operations before a switched Google or Apple sign-in could be
verified through the dashboard on the original PAR. That end-to-end check remains open
for both providers.

## Follow-up on the reported refusal

- Date: 2026-11-22, 11:47–11:52 JST. Access `1835e332a`, Governance `ee7adee90`.
- Owner-operated flow: Visa issued PAR with 201 and Auth Sign In returned 200. The
  switch POSTs returned 400 on Auth, with no corresponding Visa toggle GET. The
  subsequent cancel POST also returned 400. Neither request log records a refusal
  reason.
- A read-only check of the authorization in the incident window found a pending
  parent and one redeemed Sign In admission. The ceremony had an Apple start
  record, no recorded authentication evidence, and a false durable progress
  predicate. The available records did not isolate the exact Auth guard that
  returned 400.
- Separate Chromium contexts at 11:49 reproduced all four provider-start and Back
  paths. The switched selection returned 200, the old callback returned 410,
  and the new selection remained usable. There was one PAR per flow and zero
  Base requests while switching. This run used the provider selection pages
  without completing provider authentication.

The owner-operated switch-to-dashboard check on the original PAR remains open
for both providers.

## Auth refusal diagnostics and development edge access

- Date: 2026-11-22, around 12:00 JST. Access `4f278407b`, Governance `ee7adee90`.
- Auth emits `auth.sign_entry_exit.refused` with the controller and a fixed refusal code.
  Tests cover the Fetch Metadata refusal and stale page binding, and confirm that the
  page marker is filtered. No Cookie, OAuth state or page marker is included in the event.
- After Cloudflare Access was enabled, unauthenticated HTTPS requests through Cloudflare
  returned 403 for Visa Discovery, JWKS, PAR and the token endpoint. The public Base
  and Auth entry URLs also returned 403 to the unauthenticated probe.
- The same development Visa origin served Discovery 200 (expected issuer and JWKS
  member) and JWKS 200 (one public key). Empty requests to the direct origin's PAR
  and token endpoints reached Rails and returned 400 `invalid_request`.
- The actual Governance development discovery client returned
  `ConfigurationUnavailable` against public Visa. A cold Base sign-in therefore
  stops at Discovery, before it can send PAR or use JWKS. The edge policy's exact
  refusal rule was not inspected or changed.
- Targeted Rails suite: 33 tests and 247 assertions, zero failures, errors or skips.
  Scoped RuboCop: seven files, zero offenses.

The earlier Auth 400 did not recur with a captured refusal event before edge access
became a blocker. The browser-specific cause and both provider switch-to-dashboard
checks are still open.

## Verification after scoped Cloudflare Access Bypass

- Date: 2026-11-22, around 12:04–12:11 JST. Access `20ec550de`.
- The owner temporarily bypassed Access on Visa Discovery, JWKS, PAR and token.
- From Governance, the standard outbound HTTP client reached Rails on all four
  paths. Discovery and JWKS returned 200. Empty form POSTs to PAR and token reached
  the Visa controllers and returned 400 `invalid_request`.
- The actual Governance Discovery client loaded the Visa JWKS endpoint. An independent
  Chromium test issued a genuine PAR (201), followed Visa authorization (303), and
  reached the Auth Sign In selection (200).
- A separate generic Python HTTP probe still returned Cloudflare 403 with error
  1010. Chromium and the Governance HTTP client reached the same Discovery URL
  successfully.
- No owner-operated Google or Apple callback was observed in the verification
  window. The switched-provider dashboard checks are still open.

### Google switch-to-dashboard result

At 12:17:53–12:18:05 JST on 2026-11-22, the owner started at Base App and
switched from Sign In to Sign Up and back to Sign In before completing Google
authentication. The logs show one PAR 201, two Visa switch 303 responses, Google
callback 303, Visa result 303, token exchange 200, Base callback 303 and
dashboard 200. The single PAR receipt, two switched Auth admissions and Google
authentication evidence belonged to the same Visa authorization. A read-only
check matched that authorization to the completed Base attempt and installed
session. The earlier Google attempt in the same window had zero switches and
was excluded from this result. The Apple switch-to-dashboard check remains open.

### Apple retry and stale session progress refusal

The owner-operated Apple attempt on 2026-11-22 at 12:19 JST reached Auth Sign In
after PAR 201. The Auth switch POST failed with 400 and
`method_in_progress_in_session`, before Visa received a switch or Auth received
an Apple callback. A read-only check found a pending parent, a redeemed Sign In
admission, and no durable authentication progress in that ceremony.

The switch now checks contact-flow session state against the admitted ceremony.
Passkey progress uses the existing durable method-start record. Old contact or
challenge data in a Rails session cannot block a fresh ceremony. The regression
test covers both current and obsolete contact context, and the existing
method-start test continues to cover refusal after durable progress.

Targeted Rails tests: 13 tests, 179 assertions, zero failures, errors or skips.
Scoped RuboCop: two files, zero offenses. An independent Chromium run passed all
four Google/Apple start, Back and Switch cases, with a single PAR per case and
safe refusal of stale callbacks. The owner's switched Apple sign-in through the
dashboard still requires provider authentication in the browser.

### Apple switch-to-dashboard result

At 12:29:19–12:29:46 JST on 2026-11-22, the owner started at Base App,
switched to Sign Up and back to Sign In, and completed Apple authentication.
The logs show PAR 201, two Visa switch 303 responses, Apple callback 303,
Visa result 303, token exchange 200, Base callback 303 and dashboard 200.
The single PAR receipt, two switched admissions, and Apple authentication
evidence belonged to the same Visa authorization. The matching Base attempt
was completed and had installed a session. Both Apple and Google now have
owner-operated switch-to-dashboard evidence.

## App cancellation retry and restart

On 2026-11-22, an independent Chromium context submitted one Auth cancellation
form three times concurrently. Before the fix, the responses were 303, 400 and
400. The redacted Auth reasons were `transaction_conflict` (two preparations
competed) and `ceremony_binding_mismatch` (one request saw the already canceled
ceremony). The earlier single 400 had no recorded reason and could not be
matched conclusively to this reproduction.

Auth now relocks the authorization, admission, and ceremony before committing.
A short retry with the same original browser proof returns the committed
redirect and leaves browser cookies untouched. If Switch already replaced the
admission, the old Cancel cannot change its parent.

After the fix, the same Chromium test returned three 303 responses with one
distinct redirect and only one response that set cookies. The browser followed
the Visa redirect to the Base interruption screen. The on-screen sign-in link
led to Base Sign In, and Continue issued a different PAR and reached Auth's
Sign In selection. Single cancellation and restart also passed from the
initial selection, after a Switch, after Back from Apple, and from the
passkey, email, Secret, email registration, and telephone registration pages.

The affected Rails suite passed 44 tests and 729 assertions. Coverage included
concurrent preparations, replay at the ten-second boundary, unrelated browser
proof, and a Switch winning before a prepared Cancel. Scoped RuboCop passed.

### Owner-operated cancellation and passkey restart

On 2026-11-22 the owner repeated the test in the browser that previously
showed a cancellation 400. At 12:43 JST, Auth cancellation POST returned 303
to Visa, Visa cancellation GET returned 303 to the Base callback, and Base
displayed the interruption screen with 200. The original Visa authorization
was canceled and had no redeemed code or installed Base session. No new
cancellation 400 was observed for this trial.

At 12:45 JST a separate Base Sign In attempt issued a new PAR (201).
Passkey verification and the Visa result returned 303, the token exchange
completed with 200, and the Base callback redirected to the dashboard,
which returned 200 after selection. Read-only correlation confirmed that
the new Visa authorization matched the completed Base attempt and installed
session, independently of the canceled authorization. No browser proofs or
authorization values are recorded here.
