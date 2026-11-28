# OIDF FAPI 2.0 happy-flow, client 2 redirect URI and F7 (2026-11-27)

- HEAD: `d29379d77dd7bae83888f7c098cb3bc9f725ba55`, with uncommitted changes. The results below
  depend on the uncommitted changes listed under each finding.
- Target: `https://visa.umaxica.app` (local Access through the Cloudflare tunnel, development mode).
- Suite plan: FAPI2 SP Final `5o1eJAUG8qbaV` (alias `umaxica-visa-app`). The owner signed in by
  Google for each browser step.

## Regression recheck of previously passing modules

All 16 runs that passed on 2026-11-25 passed again with the same success counts: Config OP
(aCotMyM6dDTYRcP, 36), FAPI2 discovery on both plans (3FnHNkY3MiA7rjB, mO9UlcOwXC2Xnp1, 27),
RP-Initiated Logout discovery (PVDwQazJC8pr2Aa, 9), Back-Channel Logout discovery (PUc2syiCypAoWHw,
11), and eleven PAR-level FAPI2 modules (for example ensure-invalid-client-assertions-fail,
bnxQ8oxOSDZkuAu, 127).

## F4 confirmed in the suite

`happy-flow` (6eXF7myGtMV3sB3): the authorize request with
`client_id, redirect_uri, request_uri, response_type, scope` reached the Auth sign-in page; client 1
passed through token, userinfo and resource checks (170 success). The run then failed at client 2's
PAR (`400 invalid_request`).

## F8: client 2 redirect URI

- Diagnosis: a new diagnostic log `oidc.par.rejected` (error code, exception class and raising
  method only; no request values) in `OidcPushedAuthorizationRequestCoordinator` reported
  `OidcClientRegistry::InvalidRedirectUri` from `validate_redirect_uri!` (run JBcp7B3IDdc8I4F).
- Cause: FAPI 2.0 plans send client 2's callback as `…/callback?dummy1=lorem&dummy2=ipsum`; Visa
  registered both conformance clients with `…/callback`.
- Change: `oidf-conformance-2` is registered with that exact query
  (`app/values/oidc_client_stores_static_client_store.rb`, ADR `oidc-rp-scope-umaxica-tlds-only.md`
  decision 6). Test: `test/values/oidc_conformance_suite_clients_test.rb`.
- Result: client 2's PAR returned 201 in J5AlOGXrvA0OGFs and Elvp3JonL8Otrv5.

## F7: session-limit resolution refused when a hidden root becomes visible

- Symptom: `POST /sign/in/resolution` returned 400 ("このログインは終了しました") when the browser
  still held a Visa root from an earlier run and the actor was at the session limit (runs
  P1sQcq7TH6NSsEc, mHNeDPwHQddmiwo). Clearing the `umaxica.app` cookies avoided it.
- Cause: the Visa root cookie is `SameSite=Strict`. The authorization (from the suite) and the
  result return (from Google) arrive through cross-site redirects, so admission recorded
  `base_token_id = nil` and the resolution GET saw no root; the same-origin POST presented the root,
  `result_root_context_matches?` failed, and the finalizer refused `browser_session_present`.
- Change (owner decision, recorded in `adr/root-login-establishment-boundary.md`, hidden-root
  amendment): a root of the authenticated actor that was hidden at admission is accepted and
  replaced; another actor's root is still refused (`browser_identity_changed`). Files:
  `app/services/base_auth_admission_coordinator.rb`,
  `app/operations/visa_app_oidc_authorization_result_finalizer.rb`.
- Tests: `test/services/base_result_root_visibility_test.rb` (no root, same actor, other actor, no
  actor yet, other browser) and three finalizer cases (same actor replaced, other actor refused,
  cancellation). Finalizer, resolution and visibility tests: 66 runs, 0 failures. Related suites (39
  files): 264 runs, 7 errors; the same 7 errors occur with the change removed (OIDC handoff and
  session reset, email registration, passkey CSP tests), so they are pre-existing.
- Suite result: `happy-flow` Elvp3JonL8Otrv5 FINISHED with WARNING, 247 success, 0 failure. In
  client 2's sign-in the browser held client 1's root; the resolution POST returned 303 and one root
  was rotated, confirming the replacement path.

## Remaining warnings

`EnsureIdTokenDoesNotContainNonRequestedClaims`: the ID Token carries `authentication_epoch`, `typ`
and `act`, which were not requested. Owner decision 2026-11-27: record only.

- `typ` (`"id-token+jwt"`, duplicating the JOSE header) and `act` (realm string, conflicting with
  the RFC 8693 actor object) are added in `SecurityJwtOidcIdTokenCodec.build_payload` and are
  required by its `decode`, which RP-Initiated Logout uses for `id_token_hint`. Both are already
  listed in `docs/backlog/2026-11-23-oidc-endpoint-conformance-and-dpop-hardening.md` item 6.
- `authentication_epoch` is added for APP in `OidcIdTokenIssuer#payload`. No reader of the ID Token
  claim was found in this repository; RPs in other repositories were not checked.
- Removing any of them changes the ID Token contract and needs the external RPs checked first.

## Not verified

- The other 51 FAPI2 flow modules were not rerun.
- Real-user impact of F7 outside the conformance suite was inferred from the code path, not
  observed.

## Full FAPI 2.0 plan run (2026-11-27 to 2026-11-28)

All 53 modules of plan `5o1eJAUG8qbaV` finished with no FAILED result: 43 PASSED, 1 WARNING
(happy-flow, the ID Token claims above), 2 SKIPPED (claims parameter and mTLS alias, not
applicable), 7 REVIEW. The owner signed in by Google for each browser step.

REVIEW modules ended on a Visa error page
("認証要求を確認できません。ログインを最初からやり直してください"), and the agent uploaded that
screenshot: #18 different nonce inside and outside the request object, #19 different state, #22
state only outside the request object, #25 authorization without PAR, #44 reused request_uri, #45
expired request_uri, #46 request_uri of another client. #22 prefers successful authentication that
ignores the outside `state`; the error page is permitted but may be questioned in review. The error
text does not name the mismatched parameter.

### F9: cancel from Auth blocked by form-action

- Symptom: #3 user-rejects-authentication; cancelling on the Auth sign-in page stayed on Auth and a
  second submission returned 410 "この操作はできません".
- Cause: Auth pages named Visa in CSP `form-action` but not the relying party callback that ends the
  cancel redirect chain (`POST /sign/cancellation` -> Visa `/oidc/cancellation` -> RP).
- Change: `RegisteredRpFormTargets#oidc_cancellation_form_origins` adds the registered callback
  origins of the realm; the nine Auth controllers with a cancel form use it. Test:
  `test/integration/auth_cancellation_form_action_test.rb` (12 pages, unset alias).
- Result: #3 PASSED (oInF0aZsVHLFg8Q, 80 success).

### F10: DPoP proof checks stricter than RFC 9449

- Symptom: #41 dpop-negative-tests FAILED (SPksibn659lsi5g): htu with query/fragment, a 15-byte
  `jti`, and upper-case scheme/host were refused with 401.
- Change and reasons: `adr/dpop-proof-request-binding.md`; tests in
  `test/lib/dpop_proof_verifier_test.rb`.
- Result: #41 PASSED (Fx8FMBWmDv1WZ1U, 385 success).

### F11: refresh nonce challenge consumed the client assertion

- Symptom: #42 refresh-token; the retry after `use_dpop_nonce` reused the client assertion and was
  refused as `invalid_client` (FuPx8V5AroOrlPr).
- Change and reasons: `adr/dpop-nonce-challenge-before-client-assertion.md` (non-consuming nonce
  read before client authentication; other error precedence unchanged). A first attempt that moved
  all DPoP validation earlier changed 12 existing error-precedence tests and was replaced.

### F12: refresh with a new DPoP key left the grant on the old key

- Symptom: #42; UserInfo refused the refreshed token with `invalid_token` (VkzQATgiMunHceY).
- Change and reasons: `adr/dpop-key-rotation-on-refresh.md`; tests in
  `test/services/oidc/token_exchange_service_test.rb`.
- Result: #42 PASSED (PPkhebXD0PzagoQ, 339 success).

### Operational notes from the run

- The token endpoint limit of 10 requests per minute per IP returned 429 during #42 because the
  suite sends all calls from one address (6fhxh42g6CdH8fr). Waiting about a minute before client 2's
  sign-in avoided it. Whether the limit suits a busy RP is an open owner decision.
- PAR `request_uri` lives 60 seconds; waiting after PAR creation expired it (Slcvj2n1TQmiHKL,
  cciugz6iJfDGZ7v). The wait belongs on client 2's sign-in screen, after authorize.
- #43 counts visits only through the suite's own "Visit URL" button.
- The suite session expired once (API 401); signing in again resumed the run.

### Local test status for these changes

Each change ran its own tests green and RuboCop clean; Brakeman reported no warnings. Broader
related suites were compared with the change removed; every remaining failure also occurred without
the change (OIDC handoff and session reset, email/Apple/Google registration answers, step-up codes,
Passkey CSP and callback, Org code redemption, userinfo availability, security header initializer
scan).

## Manual RP-Initiated Logout check (2026-11-29)

After another agent's logout changes (uncommitted working tree on `6a891335b`), a fresh sign-in
through FAPI 2.0 module #4 (nWCk7JEquNukYP8, PASSED) issued an ID Token for `oidf-conformance-1`.
From `www.certification.openid.net`, `GET /oidc/logout` with that `id_token_hint`, the registered
`post_logout_redirect_uri` and `state=manual-logout-4` gave: `GET /oidc/logout` 302 then 200
(confirmation page), `POST /oidc/logout/confirmation` 303, and the browser arrived directly at
`.../post_logout_redirect?state=manual-logout-4`. Earlier the same request returned 403
(`missing_access_token`), and before the direct-return change the return stopped at Jump ("無効な
Jump リクエスト"). The suite page there answered "Illegal test state change: FINISHED -> RUNNING"
only because module #4 had already finished; it is not a Visa error. The OIDF logout plans
themselves remain blocked by F1-F2.
