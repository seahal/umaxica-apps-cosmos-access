# Access and Governance sign-flow regression

Both runs used the current working trees with unrelated uncommitted changes, sequentially
against the local test databases. No browser or staging suite was run.

| Repository | HEAD | Tests | Assertions | Failures / errors / skips |
| --- | --- | ---: | ---: | --- |
| Access | `3088236132fe5f388a1b892b5beaa418ae736f4a` | 91 | 1294 | 0 / 0 / 0 |
| Governance | `dc07df1d36fce8985b5b8c1c2fbed26fa35027c7` | 47 | 628 | 0 / 0 / 0 |

Access command:

```sh
direnv exec . bin/rails test \
  test/controllers/auth/app/base_app_{email,apple,google,telephone}_registration*_test.rb \
  test/controllers/visa/{oauth_pushed_authorization_requests_controller,oauth_refresh_after_stop}_test.rb \
  test/services/visa/app/oidc_authorization_result_finalizer_test.rb \
  test/integration/oidc_logout_realm_acceptance_test.rb
```

Governance command:

```sh
direnv exec . bin/rails test \
  test/operations/{client_registration_start_committer,base_fapi_login_finalizer,base_fapi_login_exchange_operation}_test.rb \
  test/integration/{base_visa_browser_status_deadline,base_visa_logout_return,rp_backchannel_logout_receiver}_test.rb
```

The broader CI gates have not passed. The
[App session selection browser recheck](../docs/backlog/2026-11-21-app-session-resolution-browser-recheck.md)
and [review of Base recovery after Visa logout refusal](../docs/backlog/2026-11-21-base-local-sign-out-after-visa-refusal.md)
remain open. The staging conformance suite has not run.

## Visa protocol boundary follow-up

Access `d362b535b6279a4dbde92eb9de4bff00c8b087d9` passed 74 tests and 370
assertions with no failures, errors or skips on the local test databases.
This run used the existing worktree, including unrelated changes to the
authorization request resolver.

```sh
direnv exec . bin/rails test \
  test/services/{oidc_client_assertion_jwt,oidc_token_exchange_boundary,oidc_access_token_authenticator,dpop_proof_state_store}_test.rb \
  test/lib/dpop_proof_verifier_test.rb \
  test/resolvers/oidc_authorize_request_resolver_test.rb \
  test/integration/oauth_authorization_server_metadata_test.rb
```

The run covers selected checks for issuer-string client assertions, token
exchange, DPoP, authorization request parsing and OAuth metadata. It does not
establish deployed conformance, Step-Up acceptance or browser interoperability.

## Browser acceptance coverage at the current revisions

Reviewed Access `f07fa7a8cea482abf799b05986e867527adcc8c1` and Governance
`fb91562e0f4b2e3372484c600f3dd55b8b9ab417`. Both worktrees had unrelated changes.
This is a reconciliation of recorded browser runs and outstanding checks.

| Journey | Recorded browser evidence | Current verification gap |
| --- | --- | --- |
| App email registration and OTP sign-in | [Development registration and sign-in](2026-11-20-base-app-email-otp-browser-V6N4.md) reached Base. The [current Chromium history tests](2026-11-21-access-test-db-rebuild-A7K2.md) covered registration before OTP verification and a stale sign-in form. | Combined Access and Governance Chromium check after sign-in OTP issuance. |
| App telephone registration and passkey sign-in | [Development registration and dashboard](2026-11-20-base-app-telephone-passkey-browser-T6K2.md). | Browser rerun on the current revisions. |
| App Google and Apple registration and sign-in | [Google](2026-11-20-base-app-google-registration-login-P4N8.md) and [Apple](2026-11-20-base-app-apple-registration-login-A6K3.md) reached Base after separate sign-in. Current callback tests cover provider selection and refusal. | Browser rerun after explicit confirmation-route selection. |
| App Secret sign-in | [Development sign-in](2026-11-20-base-app-secret-sign-in-browser-S8R4.md) reached Base. | Browser rerun and separately deferred Step-Up-based reissuance. |
| App session selection | [Development at-capacity run and locking tests](2026-11-21-app-session-resolution-recovery-8N4Q.md). | Post-abandonment replacement across two real browser profiles. |
| App and Org sign-out | [App Chromium](2026-11-20-base-app-logout-chromium-retest-J9M4.md) and [Org Chromium](2026-11-20-base-org-logout-chromium-Q8D5.md) have earlier browser observations; [current race and boundary suites](2026-11-21-visa-base-logout-regression-L7V2.md) passed. | Current Org browser recheck and owner-held review of recovery after Visa refusal. |

The [last full Access CI run](2026-11-21-access-test-db-rebuild-A7K2.md) ended with
63 Rails failures and six errors. Subsequent scoped fixes have passed their
targeted tests. A passing full run, a staging conformance run, and a reference RP
run are unverified. The PS256-only OIDC Discovery difference remains recorded in
the [Base FAPI specification](../specs/base-app-fapi-login/spec.md).

## Follow-up after browser coverage reconciliation

The latest recorded full working-tree runs were
[Access at c47db78a8](2026-11-21-access-ci-follow-up-J4C8.md), with 31 Rails
failures and six errors, and Governance at `0ed7c3698`, with 23 Rails
failures and 15 errors. Neither full CI passed. These runs predate some
subsequent targeted fixes.

- Registration regressions passed on the test databases (Access
  `c662152119e056662d06f5c964eeb503444b0592`, 22 tests; Governance
  `dee752560`, 18 tests). They covered OTP races, controller handling of the
  four App methods, and Governance cancellation and uniqueness. The existing
  worktrees included unrelated changes.
- The [App toggle browser recheck](../docs/backlog/2026-11-20-app-sign-toggle-admission.md#live-browser-recheck)
  remains open in both directions. Governance now records a refusal reason
  without credential values, and stale or malformed toggle requests receive
  a plain, no-store 400. The browser access host was unavailable in an
  attempted follow-up.
- The [Visa status ownership gap](../docs/backlog/2026-11-21-visa-session-status-runtime-ownership.md)
  was fixed and tested with both owning roles simulated. Verification in
  independently booted processes and the current Org browser logout still
  remain open.
- The [availability classification gap](../docs/backlog/2026-11-21-auth-sign-entry-classification.md)
  and [browser refresh reuse audit projection](../docs/backlog/2026-11-21-op-refresh-reuse-chronicle-identity.md)
  still need decisions on outstanding ceremonies and audit identity storage,
  respectively. These are separate from the standard OAuth token exchange.

No new full browser run or staging conformance run is established by these
checks.

## Focused regression reruns

The existing local test databases were used with `RAILS_ENV=test`. The
working trees contained unrelated edits. At Access `b10cf5071` and
Governance `42c94f325`, these runs finished with zero failures, errors or
skips:

| Scope | Access tests / assertions | Governance tests / assertions |
| --- | ---: | ---: |
| Auth and Visa toggle, PAR and resolution including locking, and Base sign entry and attempt admission | 46 / 679 | 17 / 212 |
| Current-device logout, realm acceptance, notification failure and refresh races, and Base return and notification receiver | 74 / 1022 | 18 / 198 |
| App registration controllers for all four methods, social registration middleware, email OTP race and OAuth server metadata | 30 / 320 | — |

These are Rails tests. Browser acceptance and staging conformance remain
open, and the full Access CI is tracked separately.

## App sign-in method regression

At Access `7595c229f` with unrelated worktree changes, the local test
database run passed 26 tests and 224 assertions. It covered App passkey
and challenge availability, email OTP controller and operation, Secret
controller, and Google and Apple browser start and callback boundaries.
In particular, social callbacks preserve the newer attempt on replay
and only report the account verified for the current sign-in. This test
run did not contact the external providers or establish a Base browser
session for each method.

## Development cache headers at sign entry

Anonymous HTTPS GETs with no session cookies returned 200 and
`Cache-Control: no-store` from Base App and Org `/sign`. Auth App
`/sign/in` and `/sign/up`, and Auth Org `/sign/in`, returned 400
with `private, no-store`. Auth Org `/sign/up` returned 503 with
`no-store`. Cloudflare reported `DYNAMIC` for all those responses.
Unrouted counterparts returned 404. These observations apply to the
development edge and these entry requests. They do not cover
authenticated pages, browser history restoration, or CloudFront.

## Org entry in development Chromium

Two fresh Chromium contexts reached the normal Org passkey screen.
Base sign entry returned 200 and its form POST returned 303. Visa
observed a PAR reference on the first authorization GET and returned
303 on both its entry and its continuation. Auth sign-in and the
top-level passkey screen each returned 200. A separate non-navigation
GET to the passkey URL returned 503 on each run. The browser checks
did not submit a credential or establish a Base session.

A third Chromium run classified the preceding 503 as an `other`
resource request with a browser purpose of `prefetch`. The subsequent
top-level `document` request had no prefetch purpose and returned 200.
This confirms the 503 was separate from the user's navigation. It
does not establish which infrastructure or application layer emitted it.

The local structured Access log contained 45 Org passkey GETs with
200 and two with 400, with no 503 recorded for that controller and
path. The Rails navigation guard rejects speculative requests before
reading admission. The log also lacks a shared request identifier, so
it cannot identify the layer that emitted the observed prefetch 503.

## Live Visa metadata

Curl received HTTP 200 for OIDC Discovery and OAuth Authorization Server
Metadata on both development Visa hosts. All four documents advertised
the matching issuer, mandatory PAR, private_key_jwt, S256, the
authorization-response issuer parameter, and PS256 DPoP. Only Discovery
advertised the PS256 ID token algorithm. A preceding Python urllib
request to App Discovery returned 403; the source of that difference
was not established. This is a metadata check, not a conformance-suite run.

A development Chromium check also verified `no-store` on the observed
Base, Visa and Auth responses during both App toggle directions and
the Org entry through the passkey form. It covered the successful
200 and intervening 302/303 responses, and the separate Org prefetch
503. No credential was submitted. The check did not exercise the
authenticated dashboard, result consumption or callback.

## Acceptance scope after the browser reruns

- AC-1/AC-3: The App at-capacity passkey run reached the dashboard in
  the earlier recovery evidence. App toggle passed in both directions in
  Chromium. Org reached the normal passkey screen in Chromium. The
  latest Org probe did not establish a Base session.
- AC-2/AC-4: Local protocol regressions and the independent-connection
  App resolution lock test passed. The live two-browser replacement
  scenario and deployment-specific race and cache cases remain open.
- AC-5/AC-6: Remaining RP rollout and the staging/reference-RP runs
  are deferred. The owner-approved PS256-only OIDC Discovery deviation
  remains documented.
- AC-7: Development viewer TLS and selected no-store responses were
  measured. CloudFront, origin transport and recovery remain unverified.
- AC-8/AC-9: The design and handoff are recorded. Step-up reactivation
  remains a separate acceptance item for both Base realms.

The [App replacement trial](../docs/backlog/2026-11-21-app-session-resolution-browser-recheck.md)
needs access to a dedicated account in two browser profiles. The
[Org capacity work](../docs/backlog/2026-11-21-org-fapi-session-capacity.md)
needs route and persistence decisions. The
[logout refusal recovery](../docs/backlog/2026-11-21-base-local-sign-out-after-visa-refusal.md)
needs the independent review requested by the owner. The full CI runs
are still red.
