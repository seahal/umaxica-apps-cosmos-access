# Access test database rebuild and sign-flow verification

Access HEAD before the test fixture changes: `902436ab91d4b1e94faa03bdd95e6938774b27c5`.
The worktree included unrelated staged and unstaged changes. Scope was the Access test
configuration on its fixed Unix socket. The catalog guard verified the configured test names;
the Governance socket was distinct. Development and production databases were outside the
operation.

The authorized rebuild ran `bin/rails db:drop db:create` and `bin/rails db:test:prepare`
under `RAILS_ENV=test` with the Access test process lock. Rails dropped and recreated 15
writer test databases and logged 742 completed migrations. The preparation task used
`skip_initialize: true`. Normal test execution prepared the worker copies.

The first scoped run had 160 tests, 2,141 assertions, zero failures and four errors. Two
suites loaded the Org token fixture without its required binding-method fixture. Adding that
fixture to their explicit fixture lists fixed all four errors. Scoped RuboCop passed on both files.

```sh
direnv exec . bin/rails test \
  test/controllers/auth/app/base_app_{email,apple,google,telephone}_registration*_test.rb \
  test/controllers/auth/app/sign/in/secrets_controller_test.rb \
  test/controllers/auth/app/passkey_challenge_availability_test.rb \
  test/controllers/visa/{oauth_pushed_authorization_requests_controller,oauth_refresh_after_stop,op_dependent_endpoints_unavailable}_test.rb \
  test/services/visa/app/oidc_authorization_result_finalizer_test.rb \
  test/integration/{oidc_logout_realm_acceptance,oidc_current_device_logout}_test.rb
```

Result: 160 tests, 2,293 assertions, zero failures, errors or skips.

`direnv exec . bin/ci` exited 1. Test database setup, Rails boot, ERB, dependency audits
and the authentication invariant gate passed. The latter ran 21 tests and 90 assertions
with zero failures or errors. The full Rails suite ran 5,968 tests with 40,438 assertions,
74 failures, seven errors and zero skips. Repository knowledge, JavaScript style and
tests, Ruby style (178 offenses), and Brakeman gates also failed.

The earlier working-tree CI had 67 failures and 660 errors. The rebuild removed the
migration-start blocker. No clean-branch baseline was run, so the remaining CI failures
cannot all be attributed to a specific change. They include the previously identified
Step-Up route and authentication inventory mismatches and Auth entry classification.
Browser acceptance and staging conformance were outside this run.

## Follow-up protocol regression

At Access HEAD `f9a369036`, the following suites passed on the local Access test databases.
The run used the existing worktree and its unrelated changes.

```sh
direnv exec . bin/rails test \
  test/controllers/visa/oauth_{pushed_authorization_requests_controller,refresh_after_stop,token_rate_limit,revocations_controller}_test.rb \
  test/integration/{oauth_authorization_server_metadata,oidc_logout_realm_acceptance,oidc_current_device_logout,oidc_logout_enqueue_failure}_test.rb \
  test/services/oidc/{discovery_document,token_exchange_service,logout_request}_test.rb
```

Result: 178 tests, 2,358 assertions, zero failures, errors or skips. This run covers the
selected Visa protocol and logout paths. Browser acceptance, the staging conformance
suite and a passing whole-repository CI run remain open.

## Whole-repository CI follow-up

Access HEAD was `3bdb8c03928805885bbe46c6d7e938aaa06fc46b`. The run used the local
test databases and the current worktree with unrelated edits.

```sh
RAILS_ENV=test direnv exec . bin/ci
```

The command exited 1. The Rails suite ran 5,968 tests with 40,751 assertions, 65 failures,
six errors and zero skips. The authentication invariant gate passed with 21 tests and 90
assertions. Repository knowledge, JavaScript style and tests, Ruby style (174 offenses),
and Brakeman still failed. Test database setup and the Rails boot smoke test passed.

Compared with the first post-rebuild run, nine failure entries and one error entry cleared.
They covered social entry and callback refusal, Secret and telephone entry refusal, telephone
passkey continuation, logout of existing OP sessions, and Visa view helpers. No new failing
test names appeared in the log comparison. Both runs used a worktree with unrelated edits.

## Browser history follow-up

Access HEAD was `447e07f041cabb4e088597e3f410d4c7a6fdbe0f`. The worktree contained
unrelated edits. The JavaScript CI log named a legacy Inertia formatting failure and
a legacy Inertia test import failure.

`RAILS_ENV=test direnv exec . bun run test:e2e:rails auth-phase-history.spec.ts` started the
dedicated local Rails test server. Both cases stopped before navigation because the
Chromium build required by Playwright was missing. A rerun with the cached older Chromium
via `PLAYWRIGHT_CHROMIUM_EXECUTABLE` also stopped before navigation because Chromium could
not initialize its sandbox. Browser history acceptance remains unverified.

```sh
direnv exec . bin/rails test \
  test/values/browser_ceremony_history_value_test.rb \
  test/controllers/visa/app/sign/in/resolutions_controller_test.rb \
  test/lib/auth_phase_refusal_response_boundary_test.rb
```

The Rails run passed with 14 tests, 66 assertions and zero failures, errors or skips.

### Matching Chromium rerun

At Access HEAD `3e6194750`, Playwright's Chromium Headless Shell build 1255 was installed
in a temporary browser cache. With `PLAYWRIGHT_BROWSERS_PATH` pointing to that cache,
the same test command started both the local test server and Chromium.

Both scenarios failed before the history assertion. The sign-up scenario timed out waiting
for the email registration link on the initial page. The sign-in scenario failed during
fixture setup because the Access Rails runner no longer owns the `Client` model. The
sign-in fixture needs to follow the Governance identity boundary. These results establish
browser startup on the test environment and leave history acceptance unverified.

### Auth admission browser transport

At Access HEAD `f2a6f33114d316a20f721ff84d2c2871b6dbb848`, a temporary fixture
created a Base App authorization with a PAR context and entered through
`GET /ceremony_bindings`. The local browser request carried a cookie but the
Playwright trace showed neither `Sec-Fetch-Mode` nor `Sec-Fetch-Dest`. Auth returned
400. The admission gate requires browser document navigation metadata. The
test harness uses an HTTP origin and proxies browser requests through Playwright.
The temporary fixture edits were removed. Browser acceptance remains open.

### Chromium navigation header isolation

At Access HEAD `5327bad66`, a temporary loopback HTTP listener returned only the
two fetch metadata headers it received. Chromium sent `navigate` and `document`
on direct navigation to both `127.0.0.1` and `auth.app.localhost`. When the
Playwright interceptor reproduced the test harness's `route.fetch` and
`route.fulfill` forwarding, neither header reached the listener on either host.
This isolates the loss to the forwarding path. The browser harness needs to let
local navigations continue directly, while retaining the external-origin guard.

### Intercepted request headers

A loopback-only Chromium experiment used Playwright's `request.allHeaders()`
before forwarding through `route.fetch` with redirects disabled. Neither
`Sec-Fetch-Mode` nor `Sec-Fetch-Dest` was available on the intercepted request or
received by the listener. Switching from `headers()` to `allHeaders()` therefore
does not repair the harness. An option for further verification is a loopback
HTTP proxy that forwards the browser's original HTTP request to the fixed test
listener and rejects redirects leaving that origin before returning them. Browser
acceptance remains open.

### Fixed-target browser proxy experiment

At Access HEAD `8b0335380`, Chromium navigated through a temporary HTTP proxy
bound to loopback. The proxy accepted only the exact local Auth origin and
forwarded only to the fixed loopback listener. It rejected CONNECT and rejected
cross-origin Location values before returning them. The synthetic listener
received `Sec-Fetch-Mode: navigate` and `Sec-Fetch-Dest: document`. Both a redirect
to a synthetic external HTTPS origin and a direct request to a synthetic external
HTTP origin were refused with 403. No application requests or account data were
used. The E2E harness still needs integration and an actual ceremony rerun.

### Auth admission after proxy integration

At Access HEAD `926499be1`, a Chromium request for the local Auth admission
endpoint reached the loopback proxy with `Sec-Fetch-Mode: navigate`,
`Sec-Fetch-Dest: document` and a Cookie header. The browser still received 400
with a temporary fixture for the Base App client and PAR context. The remaining
failure is after browser forwarding, and its exact admission check has not
been established. The temporary fixture and metadata diagnostics were removed.

### App and Org Auth admission regression

Access HEAD was `30ee60f0cb7be9354dd2ba43384a0663e197ce45`. The run used the local
test databases and the current worktree with unrelated edits.

```sh
direnv exec . bin/rails test \
  test/controllers/auth/{app/app_sign_in_history,org/base_fapi_admissions_controller}_test.rb \
  test/services/{base_auth_admission_public_contract,base_auth_admission_governance_boundary,auth_admission_binding_concurrency}_test.rb \
  test/models/{auth_admission_binding,auth_admission_active_parent_uniqueness,auth_admission_confirmation_uniqueness}_test.rb
```

The run passed with 44 tests, 577 assertions and zero failures, errors or skips.
This covers the Rails admission boundary and database concurrency. The separate
Chromium fixture still returns 400 before the email registration screen.

A temporary Rails integration case at `b2161d1bc` used the Base App client's
PAR-backed authorization with sign-up intent. The case made the first Auth
admission request, confirmed the resulting binding using the existing
fixture helper pattern, then made the second admission request. Both returned
303 and the redirected GET of `/sign/up` returned 200. The case passed with
four assertions on the local Access test databases. This isolates the remaining
Chromium failure to a difference from that request sequence or its environment.
The temporary test was removed.

A second isolated Rails probe at `e274d99b8` prepared the attached and confirmed
sign-up binding before the request, matching the Chromium fixture's ordering.
The request used the Auth session cookie and returned 303, followed by 200 on
`/sign/up` (one test, three assertions). Preconfirming the binding is therefore
insufficient to explain the Chromium 400. The temporary probe was removed.

A temporary Chromium probe at `cbbc1a22b` traced only method names and source
line numbers in the Auth admission concern. The request passed the document
navigation, parent, attached cookie and confirmation checks. It entered
`redeem_admission!` and reached `consume_entry_reference!`, then returned to
the admission rescue and answered 400. This narrows the remaining difference
to admission-reference consumption in the browser test environment. The
exact refusal code was not captured. The temporary probe and tracer were removed.

A fresh Chromium probe at `43a787248` logged only the refusal code and source
location. Auth reached the `result.missing?` branch in
`BaseAuthAdmissionCoordinator#consume_entry_reference!`, returning
`invalid_admission` and HTTP 400. The PostgreSQL binding and cookie had already
passed validation. The remaining issue is the missing Valkey transport reference
at consumption, with process scope and reference expiry still to be compared.
The temporary probe and tracer were removed.

### Chromium email registration history result

After `94b26b3ee`, the targeted `auth-phase-history.spec.ts` sign-up scenario passed
on the local Access test databases using Chromium build 1255. The fixture prepared
a Base App PAR context and browser-bound Auth admission. Turnstile and delivery
used test substitutes. Back and Forward both displayed the active OTP screen
with `Cache-Control: no-store`, and no POST was sent during either operation.
This does not cover account creation, Base session establishment, or the separate
email sign-in scenario.

### Email sign-in boundary

At Access HEAD `4698ac9449f8b6616494db40f0d2edf8a013e7a7`, the local Rails
suites for the email sign-in controller, OTP operation, signed client and
response timing passed with nine tests, 69 assertions and no failures or errors.

```sh
direnv exec . bin/rails test \
  test/controllers/auth/app/base_app_email_sign_ins_controller_test.rb \
  test/operations/base_app_email_sign_in_otp_test.rb \
  test/services/client_auth_api_client_test.rb \
  test/controllers/concerns/email_otp_response_timing_test.rb
```

The Chromium sign-in spec still tries to create a `Client` in Access.
The current OTP issue path requires a verified Governance email lookup, and
the local Access-only browser server deliberately denies outbound HTTP.
An end-to-end run needs isolated Governance identity test data and a
test transport for the signed lookup. The existing browser case remains open.

The Governance API counterpart was rechecked at
`83971a8ee8f389f47f299f5783199b9dce614d27` in the local test databases with
unrelated worktree edits:

```sh
PARALLEL_WORKERS=1 direnv exec . bin/rails test \
  test/controllers/base/app/api/v0/client_authentication_proofs_controller_test.rb
```

Sixteen tests and 162 assertions passed, with no failures, errors or skips.
The email-specific case verified a signed lookup and rejected a commit with a
different confirmed contact. This verifies the Governance receiver separately
from the Access tests. The Access-only Chromium harness still lacks a signed
lookup test transport for the browser scenario.

The two current Chromium history cases also passed together at
`c53e193d8e1dd01627426ee530fb1f3084d52b08`, using the existing worktree with
unrelated edits and the local test databases. Back on an older email sign-in
form returned 410 with no redirect or Set-Cookie; the second tab still opened
the email form under its newer admission.

```sh
RAILS_ENV=test direnv exec . env PLAYWRIGHT_BROWSERS_PATH="$test_browser_cache" \
  bun run test:e2e:rails auth-phase-history.spec.ts \
  --grep 'active App email OTP|old App email form'
```

The E2E TypeScript check reported four Playwright type mismatches in UI suites
and no diagnostics in the Rails E2E files. The separate email sign-in OTP case
and a full browser-suite pass remain open.

### Whole-repository CI after the Auth retry and callback changes

At Access HEAD `32d18930d37453f9e668a52b93fe9f809846f583`,
`RAILS_ENV=test direnv exec . bin/ci` ran against the Access test databases with
unrelated worktree changes. It exited 1. Rails completed 5,970 tests and 40,771
assertions with 63 failures, six errors and no skips. The authentication
invariant gate passed all 21 tests and 90 assertions.

Compared with the previous full run, the App and Org web quota retry-hint
failures cleared and no new failing test names appeared. Repository knowledge,
JavaScript style and tests, Ruby style and the Brakeman latest-version gate still
failed. The targeted Chromium checks are separate from this command.
