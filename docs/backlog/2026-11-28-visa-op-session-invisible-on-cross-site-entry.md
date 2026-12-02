# Visa OP session is invisible on cross-site entry (SameSite=Strict root cookie)

Status: App Option B implemented and verified locally on 2026-11-28. ORG remains open and out of
scope for this change. The original report came from the OpenID Foundation conformance run and a
manual RP-Initiated Logout check against local Access. Owner: Access (Visa App and ORG). Baseline:
`6a891335b` plus working tree. Standards: OIDC Core 1.0 (§3.1.2.1 `prompt=none`, SSO), OIDC
RP-Initiated Logout 1.0 (§2, §3), OIDC Back-Channel Logout 1.0, RFC 6265bis (SameSite), RFC 6749
(§10.12 CSRF). Related:
[`2026-11-27-visa-sign-in-resolution-post-400-root-context-mismatch.md`](2026-11-27-visa-sign-in-resolution-post-400-root-context-mismatch.md),
[`2026-11-23-oidc-endpoint-conformance-and-dpop-hardening.md`](2026-11-23-oidc-endpoint-conformance-and-dpop-hardening.md)
item 1, [`2026-11-20-visa-logout-screens.md`](2026-11-20-visa-logout-screens.md),
`adr/session-token-hardening-baseline.md`, `adr/root-login-establishment-boundary.md` (hidden-root
amendment), `docs/security/logout-session-management.md`,
`evidence/2026-11-27-oidf-fapi2-happy-flow-P7K3.md`.

## Summary

The Visa root (OP session) cookie is `SameSite=Strict`
(`app/controllers/concerns/authentication_cookie_service.rb:34`). Every OpenID Provider entry point
that a relying party reaches is a cross-site top-level navigation (authorization, end session), and
the identity provider return is also cross-site. Browsers do not send a Strict cookie on those
requests, so Visa resolves `current_session` as nil even when the browser holds a live OP session.
Same-origin requests on Visa's own pages (form POSTs) do send the cookie, so the same browser is
seen as signed out at entry and signed in later.

## Observed before the App fix

1. RP-Initiated Logout with `id_token_hint` returns 403.
   - Manual check: ID Token from FAPI 2.0 run `NQ60mT2COceEfyQ` (client `oidf-conformance-1`,
     browser still signed in at Visa),
     `GET /oidc/logout?client_id=...&id_token_hint=...& post_logout_redirect_uri=<registered>&state=...`
     from `www.certification.openid.net`.
   - Visa: `GET /oidc/logout` 302 (adds `ri=jp`), then `GET /oidc/logout` 403
     "禁止された振る舞いです".
   - Log:
     `{"event":"oidc.logout.entry_refused","data":{"realm":"app","reason":"missing_access_token"}}`.
   - Code: `SignOidcLogout#handle_oidc_end_session_request`
     (`app/controllers/concerns/sign_oidc_logout.rb:77-82`) refuses a verified hint without a usable
     OP session, as `docs/security/logout-session-management.md` specifies. The design assumes the
     session is visible; on cross-site entry it never is.
2. Logout without a hint returns to the RP but leaves the Visa session alive.
   - `complete_no_hint_logout_without_op_session!` treats the browser as signed out and redirects to
     the registered return URI. The user believes they signed out; the OP session persists.
     (Inferred from code; not yet observed end to end.)
3. No single sign-on for RPs.
   - During the FAPI 2.0 run every module required a full sign-in although the browser held a live
     Visa session. `/oauth/authorize/bootstrap` admits with `base_token: current_session`, which is
     nil on the cross-site redirect chain (admission binding `base_token_id = nil`).
   - `prompt=none` from an external RP is therefore expected to always answer `login_required`.
     (Inferred; not yet tested.)
4. Session-limit resolution mismatch (F7), already partly fixed.
   - The resolution GET sees no session; the same-origin POST does. The hidden-root amendment in
     `adr/root-login-establishment-boundary.md` accepts a same-actor root at the POST. The binding
     half is committed in `6a891335b`; the finalizer half is uncommitted with the
     `visa_app_oidc_authorization_result_finalizer.rb` rename.

5. Sign-in to sign-up toggle refused while a Visa session exists (2026-11-29).
   - After the toggle was opened to every App-realm client (F6), a browser that still held a Visa
     session pressed 新規登録 on the Auth sign-in page of an external RP flow. `GET /oidc/toggle`
     returned 400; `validate_result_browser_binding!` rolled back because the admission binding
     recorded `base_token_id = nil` (cross-site entry) while the same-site toggle request presented
     the live root, and the transaction has no actor yet, so the hidden-root amendment cannot apply.
   - A browser without a Visa session toggles successfully
     (`test/controllers/auth/app/sign/toggles_controller_test.rb`, registered non-Base client).

## Why tests did not catch it

Rails integration tests send every cookie regardless of `SameSite`, so the Strict behavior of real
browsers is not reproduced. Only a browser-driven run (the OIDF suite, or a system test that crosses
sites) shows it.

## Options

A. Change only the Visa root cookie (access and refresh, both realms or App first) to
`SameSite=Lax`.

- Lax cookies are sent on cross-site top-level GET navigations and withheld from cross-site
  subresource requests and POSTs.
- Fixes SSO, `prompt=none`, hinted logout and the F7 class together.
- CSRF protection stays with Rails forgery protection and Fetch Metadata checks
  (`.agents/harnesses/rules/generic/authentication-boundaries.mdc`); Strict was recorded as defense
  in depth in `adr/session-token-hardening-baseline.md`.
- Needs an ADR amendment and a review of every GET that mutates or reveals state under the root
  cookie (GET must stay read-only). B. Keep Strict and move OP-session checks behind a same-site
  step.
- Logout: verify the request at GET without a session, render the confirmation page, and check the
  session and hint binding at the CSRF-protected confirmation POST.
- Authorization: would need an interstitial same-site navigation (no inline script allowed), and
  `prompt=none` cannot show an interstitial, so silent SSO stays impossible. C. Accept the current
  behavior for App and document that Visa offers no SSO and no hinted logout to external RPs. Not
  recommended: hinted logout returning 403 and unhinted logout leaving the OP session alive
  contradict OIDC RP-Initiated Logout expectations.

Recommendation recorded at the time: evaluate A for the Visa root cookie only, with B as the
fallback for logout if A is rejected.

## Decision (2026-11-28)

Owner selected **Option B** for App realm on 2026-11-28:

- Keep Visa root cookies `SameSite=Strict` (`adr/session-token-hardening-baseline.md`, Cross-site
  RP-Initiated Logout amendment).
- Move OP session resolution and `id_token_hint` grant-to-device binding checks from
  `GET /oidc/logout` to the same-origin, CSRF-protected `POST /oidc/logout/confirmation`, staging
  only validated request metadata in the encrypted Visa Rails session (`SameSite=Lax`).
- External (cross-site) RP SSO session reuse and `prompt=none` remain intentionally unsupported
  under `SameSite=Strict`; same-site navigations under `umaxica.app` continue to send Visa's
  host-only `SameSite=Strict` cookie.
- App stages and displays a valid request even when the OP root is absent at entry. It verifies the
  root and any hint on confirmation POST. GET does not refresh or stop authority. Same-site Base
  logout and cancel retain their existing operation binding when a root is visible at entry.
- App integration and Chromium acceptance passed. See
  [implementation evidence](../../evidence/2026-11-28-visa-app-logout-option-b-LB01.md). ORG
  cross-site behavior is unchanged and remains outside this slice.

## Acceptance for the fix (Option B, App realm)

- Decision recorded in `adr/session-token-hardening-baseline.md` (done 2026-11-28).
- `docs/security/logout-session-management.md` and `docs/security/logout-sequence.md` updated to
  Option B (done 2026-11-28).
- Browser-level proof passed in Chromium with local HTTPS fixtures for the external RP and Jump.
  Starting from a different site:
  - `GET /oidc/logout` with a valid `id_token_hint` reaches the confirmation page, `POST`
    confirmation stops the OP session, and Visa returns to the registered `post_logout_redirect_uri`
    with `state`;
  - `GET /oidc/logout` without a hint reaches the confirmation page, `POST` stops the OP session
    when signed in, and returns without authority change when signed out;
  - a hint naming another device's grant is refused at confirmation `POST` with `403` without
    stopping either session;
  - `GET /oidc/logout` stays read-only and does not stop the OP session without `POST`.
- Firefox (2026-11-30 UTC, manual, development): an RP-initiated logout from Base App reached the
  confirmation page and the confirmation `POST` stopped the OP session, as in Chromium. Other
  cases above were not repeated in Firefox. See
  [Firefox and Chromium evidence](../../evidence/2026-12-01-visa-app-rp-logout-firefox-chromium-F4C1.md).
- OIDF RP-Initiated Logout and Back-Channel Logout plans remain blocked by F1-F2 (PAR and
  `client_secret_basic` assumptions, `evidence/2026-11-25-oidf-conformance-run-K7Q2.md`); a manual
  logout check or system test is the acceptance evidence until that is decided separately.
