# Base App and Base Org step-up baseline

HEAD: `ab27388e6fb5be0d3d0eb43dbbd14c31336a7cc0`. The worktree already contained uncommitted changes.
The command ran against that worktree. The impact of those changes on test
behavior was not established because Rails did not finish booting.

`bin/rails test` was invoked with the selected PAR, pushed authorization consumption and navigation, and Auth passkey tests.
Rails exited with code 1 during configuration because `PUBLIC_AUTH_SERVICE_URL` was
missing. No assertions ran and no baseline test outcomes were established.

Implementation stopped at the Access PAR migration decision. Both existing
pushed-request tables lack the required NOT NULL purpose column. The accepted
Access specification calls for an owner decision if existing rows require a
default or backfill. No schema changes or data operations were run.

## Follow-up after the specification revisions

R-1a supersedes the original migration decision above. It specifies separate
step-up request tables and leaves the shared pushed-request tables unchanged.

`direnv exec .` loaded the approved environment. The test runner reached
PostgreSQL, but connecting to `tmp/sock/pg/.s.PGSQL.5432` returned
`Operation not permitted`. No test assertions ran.

## Test database access follow-up

The authorized test invocation connected to local PostgreSQL.

The selected Base App canonical step-up PAR controller test passed (1 run, 5 assertions). Both realm migrations were applied to the test databases. Strong Migrations initially rejected the foreign key addition, which was corrected to add the constraint without validating existing rows. The Org PAR endpoint and complete ceremony remain unverified.

Both Base App and Base Org passed the canonical step-up PAR endpoint and
no-OP-session redirect tests (2 runs, 24 assertions). Each request recorded
the dedicated row, returned its original state and issuer with
`login_required`, and consumed both pending rows.

The Auth passkey entry and challenge endpoint passed for Base App and Base Org
(2 runs, 24 assertions). The test starts from an admitted ceremony cookie.
The Org code issuance, redemption and cancellation test also passed
(1 run, 42 assertions), starting from a verified ceremony record.

The Base App and Base Org passkey HTTP flows passed through Visa PAR, Auth
handoff and credential verification, Visa completion, and DPoP code
redemption (2 runs, 87 assertions). The tests use a WebAuthn fake client
and a Governance API test double. Both preserve the existing grant.

## Remaining acceptance checks

App TOTP and email OTP Auth route tests passed (2 runs, 24 assertions)
with the signed API boundary simulated. Ordinary PAR tests passed (23
runs, 316 assertions). Two token rate-limit assertions expected
`no-store` and observed `private, no-store`; the pre-change result is unknown.

R-7 and AC-10 remain open for both realms. The existing outbox has database
CHECK constraints that reject an extra `sid_digest` payload field, and the
application writer and delivery job enforce the same closed contract. No
outbox schema changes were made. A durable, Chronicle-compatible audit
contract for this flow still needs to be agreed. Refusal and expiry redirects
also need additional implementation and verification under R-6.

## Error redirect verification

Auth and Visa now return correlated callback redirects for a bound ceremony
that expires or fails method policy. The Org code redemption test checks
the refusal and expiry responses with the original state and issuer, a
terminal ceremony, and no issued code. The Org code redemption and both
realms' PAR controller suites passed (26 runs, 452 assertions). The
corresponding Auth and Visa browser error paths still need targeted tests.

## Acceptance coverage by realm

| Criterion | App | Org |
| --- | --- | --- |
| AC-1 | `PAR persists canonical step-up claims and requires an OP session` (Base App client). | Same controller test for the Base Org client. |
| AC-1a | `base-app-ww Visa refuses a PAR whose callback and stored purpose disagree`. | `base-org-ww Visa refuses a PAR whose callback and stored purpose disagree`. |
| AC-2 | `base-app-ww PAR refuses inconsistent step-up callback and claims`; `a registered non-Base client cannot supply step-up claims to PAR`. | `base-org-ww PAR refuses inconsistent step-up callback and claims`; the registered non-Base test exercises Core App. |
| AC-3 | The live App grant and no-session PAR tests cover success and `login_required`. `base-app-ww Visa refuses step-up for another subject before Auth` verifies a signed mismatch without an Auth handoff. | The equivalent Org HTTP tests exercise the same outcomes. Both realms look up the active grant for the registered client and compare the signed expectation before admission. |
| AC-4 | `a live App OP grant completes passkey step-up and redeems the code`. | `a live Org OP grant completes passkey step-up and redeems the code`. |
| AC-4a | The final live Chromium run verified the actual Access response in Governance, callback 303 and protected page 401 → 200. | The final live Org Chromium run verified the same contract through the Org hosts. |
| AC-4b | The live App grant test verifies that a code issued before the OP session stops cannot be exchanged at the Visa HTTP endpoint after the stop. | The Org code redemption test issues a step-up code, stops the OP session, then verifies that redemption returns invalid_grant and no tokens. |
| AC-5 | The live App grant test snapshots all subject roots, device sessions and grants, including stored refresh credentials, before PAR and after redemption, then refreshes with the original token. | The live Org grant test snapshots the same state. The Org code redemption test refreshes with the original token after a successful step-up. |
| AC-6 | The live App grant test posts to Auth cancellation and verifies the registered callback, original state, issuer and no code. | The corresponding live Org grant test exercises the same HTTP contract. |
| AC-7 | The App Auth HTTP test rejects TOTP under Advanced mode. The App Visa completion test independently rejects a TOTP ceremony after a switch to Advanced mode. | The live grant HTTP test verifies Visa completion refusal when the current Security Mode no longer permits the recorded method. Org Auth also refuses a Passkey options request when the test ceremony does not permit passkey, with no code and one policy refusal audit. |
| AC-8 | The live App grant HTTP test rejects a different DPoP key, mismatched PKCE verifier, redeemed code and exchange through the Org token endpoint with the registered Org client. | The corresponding Org HTTP test checks the same cases, including exchange through the App token endpoint with the registered App client. |
| AC-9 | Ordinary PAR HTTP regression, live App passkey sign-in and the outdated-browser 406 regression passed. | Ordinary PAR HTTP regression, live Org passkey sign-in and the same cross-realm 406 regression passed. |
| AC-10 | The live App grant test checks committed and cancellation audit rows. App Auth and Visa completion verify policy-refusal audit rows. | The live Org grant test checks committed and cancellation audit rows, including the Auth and Visa completion policy-refusal cases. |

The PAR controller suite passed with the non-Base client test (29 runs,
470 assertions). The selected existing App passkey sign-in, email sign-in,
email and telephone registration passkey, sign-up CSRF, Visa session
resolution and Back-Channel Logout adapter tests passed (20 runs, 122
assertions).

The owning development databases were dumped to temporary files. Only the
step-up request and binding schema sections and their migration versions
were incorporated into the App and Org structure files. Other differences
between the development catalog and the tracked schema remain outside this update.

## Audit contract follow-up

A nullable `session_id_digest` column on each OP outbox carries the digest
without changing the JSON payload checks or existing rows. The writer records
it alongside bound step-up lifecycle events, and Chronicle's sanitizer
preserves only correctly shaped values for that digest key. PAR, Org
redemption and Chronicle delivery passed together (38 runs, 590 assertions).
Structure artifacts for the new columns and coverage of failure before a
ceremony is created remain outstanding.

The App and Org owning development databases applied the additive audit
migration, and both structure files include the generated digest column
and migration version. Both live-grant controller tests now exercise
admission refusal before the Auth ceremony and assert the correlated
callback and session digest in the durable outbox (2 runs, 105 assertions).
Requests with no authenticated OP session have no authenticated subject or
session identifier to include in this audit record.

The App and Org PAR controller tests also confirm that a step-up PAR
expires after exactly 60 seconds and returns no redirect at that boundary
(31 runs, 500 assertions for the controller suite).

## Full CI follow-up

`direnv exec . bin/ci` reached the full Rails suite after the smoke boot
and JavaScript tests passed. The run had already reported broken repository
links, incompatible Playwright TypeScript types, RuboCop findings and a
Brakeman version gate. The initial Rails run found missing model-level
nil checks for the new PAR records; these checks were added while CI was
running. Other observed Rails failures include the DPoP unknown-resource
expectation and existing resolution tests. The pre-change results for those
failures are unavailable.

The full Access run exited nonzero (5,954 Rails tests, 104 failures and
17 errors). The targeted retry passed both new PAR model contract tests
and the PAR controller suite (33 runs, 506 assertions). Review also
found that the Org cancellation route was under sign-in. The sign-in
route was restored and the dedicated verification path was tested for
both realms (2 runs, 28 assertions).

Development browser checks reached all six Auth, Visa and Base liveness
endpoints. The App attempt stopped in sign-in before step-up with a
Governance OP-origin configuration error. The Org attempt reached Auth's
sign-in passkey screen and timed out without an RP session. Both used
new test accounts and virtual credentials created in development.

App and Org retained their existing refresh credentials through step-up;
both exchanged the original refresh token successfully afterward. The
audit digest follows the OIDC `sid` (the grant public identifier) across
request, completion, cancellation and policy refusal. It does not use the
internal root identifier. PAR and Org redemption passed together (32 runs,
584 assertions). Full session and device inventory checks are still pending.

A browser recheck reached the live App step-up page after normal sign-in,
PAR and the Auth handoff. The browser driver stopped before completing
passkey verification. Org still stopped at the existing sign-in passkey
screen, before step-up. The existing pending and delivered audit reference
IDs were restored in the two local development OP cells.

Browser instrumentation confirmed that Org's existing sign-in passkey
options endpoint returns HTTP 400 before step-up. This endpoint inherits
the App options action, which loads a Client Auth ceremony session; the
failure was reproduced without changing the sign-in code. In App,
step-up passkey options returned 200 and the Access service logged 303
from assertion verification in one run. Another attempt received 429.
A retry uses the existing rate-limit window and waits for the completion
form to avoid the browser driver's navigation race.

The browser followed the App Auth assertion response after a scoped
`form-action` fix and reached the Visa confirmation form. Step-up form
responses now allow their own origin, the configured Visa origin where
needed, and the registered Base step-up callback origin for the realm.
The targeted Access suite passed (36 runs, 619 assertions). Missing
development-only Chronicle security and compliance policy rows were
restored using the existing migration values.

The final App Chromium recheck completed the live Auth assertion, Visa
confirmation and Governance callback. The protected passkey detail
returned 401 before step-up and 200 afterward. The Org sign-in options
failure reproduced in a fresh browser. Access logged
`ActionController::InvalidCrossOriginRequest` for the options POST,
before the sign-in controller could load the ceremony. The controller's
Client session lookup is a separate code observation. The failure's
pre-change runtime baseline was unavailable and no sign-in fixes were
included.

The live-grant redemption tests passed again for both realms (2 runs,
163 assertions). They assert HTTP 400 `invalid_request` for a different
DPoP key and HTTP 400 `invalid_grant` for a mismatched PKCE verifier.

AC-3 review found a protocol contract gap for the RP-expected subject.
R-2 derives the subject from the browser's live OP session. The current
Governance PAR sends essential class and authentication-time claims, but
no RP-expected subject or session identifier. Visa can enforce the
selected grant's client and bind the ceremony to that grant's subject.
Governance independently rejects a signed result for a subject or sid
different from its initiating RP session. To refuse a different RP-
expected subject at Visa before the ceremony, the PAR contract would
need an authenticated expectation. No such parameter was introduced.

The focused App OTP regression passed in both repositories. Access
`step_up_codes_test.rb` passed 2 tests and 24 assertions. Governance
`client_authentication_proofs_controller_test.rb` passed 16 tests and
162 assertions, including verified contact delivery, resend limits,
ownership and one-time use of TOTP, and the signed account status
contract in both realms. These are separate HTTP boundary tests.

The combined PAR and ordinary sign-out regression passed (37 runs, 592
assertions). The live-grant cases include both App and Org Visa HTTP
admission refusals for unsupported Security Mode. They verify the
callback error and the grant-bound policy-refusal audit. The account
status interface is stubbed in this test. The separate Org Visa
completion refusal remains service-tested only.

## Signed PAR expectation and live App and Org verification

The owner approved a signed subject expectation and the Org passkey
options repair. The final request reuses the existing client assertion
expectation type with the initiating RP subject and grant identifier
(`sid`). Visa stores their digest with the canonical claims and checks
the live OP grant before Auth. Normal PAR carries no step-up expectation.

The latest Org browser supplied same-origin fetch metadata and a CSRF
token. The failing request passed CSRF and attempted to load an Org
ceremony ID from the App table. The options action now uses the existing
realm-specific model, and App's method-start transition runs only in App.
No CSRF validation was changed. Chromium with virtual passkeys completed
ordinary sign-in and step-up in both realms. The protected read returned
401 before step-up, the callback returned 303 and the read then returned
200 in the same browser in both realms.

The final PAR, authorization boundary, sign-up CSRF and sign-out
regression passed (53 tests, 1,128 assertions). RuboCop passed for all
five Access files in this follow-up.

The final full Access CI run had 5,962 Rails tests, 84 failures and 11
errors, alongside repository knowledge, style, JavaScript and Brakeman
failures. Authentication invariants passed (21 tests, 90 assertions).
One step-up-related failure expected the retired actor lookup. Its test
now simulates a 503 at the signed account proof HTTP boundary and
asserts authorization denial without modifying the binding (1 test,
6 assertions). The remaining full-suite failures have not all been
classified against a pre-change baseline.

The signed PAR HTTP regression now checks the subject mismatch and the
grant mismatch independently in both realms. Visa returns a correlated
`login_required` response before Auth in each case. The PAR and signed
account proof dependency tests passed (37 tests, 605 assertions), and
the updated PAR test passed RuboCop.

After the App Zenith dump reconciliation, full Access CI finished with
5,964 Rails tests, 81 failures and 11 errors. All 92 failing test names
also appeared in both earlier CI logs. Authentication invariants passed
(21 tests, 90 assertions). Repository knowledge, Ruby and JavaScript
style, the Inertia mock, and the Brakeman version gate still failed.
There is no complete pre-step-up run for causal classification.

The Org Visa completion HTTP test now checks the refusal callback,
absence of a code and grant-bound audit after a policy change. The
account proof response is stubbed and the verified ceremony is
prepared using its model contract. The Visa suite passed (36 tests,
609 assertions) and RuboCop passed.

The Org Auth options boundary now has a refusal case using an admitted
ceremony fixture whose allowed methods exclude passkey. It verifies the
callback error, cancellation, no code and the grant-bound audit. The
combined Visa suite passed (36 tests, 619 assertions); RuboCop passed.

The combined final focused regression passed. Access ran 52 tests
and 1,163 assertions covering PAR, the ordinary Visa authorization
boundary, step-up OTP, and account-proof dependency refusal.
Governance ran 122 tests and 846 assertions covering the RP start
and callback, outage observability, proof controller, and route
ownership. Both runs reported zero failures and errors.

The outdated-browser regression returned 400 because the normal
sign-in GET controllers did not declare the standard browser gate.
They applied navigation and admission validation first. After owner
approval, both sign-in GET actions used the existing Rails modern
browser gate. The gate excludes HEAD and other actions. The browser
allowlist, Visa authorization boundary, PAR and App history suites
passed (52 tests, 1,223 assertions), and RuboCop passed for both
controllers. Full CI was not rerun for this targeted fix.

After adding Rails's standard browser gate to ordinary sign-in GET,
Chromium completed sign-in and step-up again in both realms (protected
page 401, callback 303, protected page 200). The final Access CI at
HEAD `4ae7d730c4cbf840efccc7e6b8f68770bf5603a7` ran 5,965 Rails tests,
with 75 failures and 8 errors. All 83 failing test names appeared in
earlier CI logs. The outdated-browser allowlist test did not fail.
Authentication invariants passed (21 tests, 90 assertions).
