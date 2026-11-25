# CSRF and XSS security audit findings

Archive note: closed and archived on 2026-11-23 (CSRF-1 and XSS-1 remediated 2026-11-22; CSRF-2 tracked in `docs/backlog/2026-11-21-csrf-protection-rethink.md`; remaining CSP directives tracked in `docs/backlog/2026-11-22-security-audit-csp-style-src-https-wildcard.md`).

Status: open (read-only static audit recorded on 2026-11-22). No implementation change is authorized
by this entry.
Baseline: `1835e332a7ff8c0cfaf82f83e02c9a6722c39851` plus working tree (audit conducted against
`55c80660a` plus working tree).
Companion entries exist in Governance, Press and Sphere; each repository owns its own findings and
follow-up decisions.

## Summary

| Severity | CSRF | XSS | Total |
| :--- | :---: | :---: | :---: |
| High | 0 | 0 | 0 |
| Medium | 1 | 0 | 1 |
| Low (defense-in-depth) | 0 | 1 | 1 |
| Informational | 2 | 1 | 3 |

No exploitable XSS (Reflected, Stored or DOM-based) or raw HTML sinks were found in `app/`, `lib/`
or `src/`. One **Medium** CSRF defect was found on `GET /oidc/logout` (both App and Org Visa
surfaces).

## Findings

### [Medium] CSRF-1: Cross-site Logout CSRF and session wipe via `GET /oidc/logout` (Remediated 2026-11-22)

- **Resolution (2026-11-22)**: Removed `clear_oidc_logout_browser!` from
  `SignOidcLogout#complete_no_hint_logout_without_op_session!` and added
  `oidc_logout_invalid_get_navigation?` in `app/controllers/concerns/sign_oidc_logout.rb` to refuse
  non-navigate, framed/non-document and speculative (`Sec-Purpose: prefetch`/`prerender`) `GET`
  requests with `403`. Regression coverage added in
  `test/integration/oidc_current_device_logout_test.rb` for both `app` and `org` realms.

- **Locations**:
  - `config/routes/visa.rb:87` (`resource(:logout, only: %i(show create), controller: :logouts)`)
  - `app/controllers/visa/app/oidc/logouts_controller.rb:20-22`
  - `app/controllers/visa/org/oidc/logouts_controller.rb:20-22`
  - `app/controllers/concerns/sign_oidc_logout.rb:68-82, 283-301`
  - `app/services/oidc_end_session_request.rb:30-36, 100-116`
  - `app/controllers/concerns/authentication_cookie_service.rb:28-38`
- **Observed behavior**:
  1. `GET /oidc/logout` is exempt from Rails forgery protection and from
     `AuthorityController#require_authenticity_token_for_unsafe_request!`. Unlike other Visa/Auth
     `GET` handoffs (`BaseFapiAuthorizationResult`, `BaseFapiAuthAdmission`,
     `BasePushedAuthorizationNavigation`), `SignOidcLogout#handle_oidc_end_session_request` does not
     check `document_navigation_request?` (`Sec-Fetch-Mode: navigate` / `Sec-Fetch-Dest: document`),
     `speculative_navigation_request?` or `Sec-Fetch-Site`.
  2. Any third-party site can trigger a cross-site `GET` (subresource element or top-level
     navigation) to `/oidc/logout?client_id=<registered_client_id>&post_logout_redirect_uri=<registered_uri>`
     using public client metadata (for example `base-app-ww` or `base-org-ww`).
  3. Because Visa's OP credential cookies (`__Host-access`, `__Host-refresh`, `__Host-dbsc`) use
     `same_site: :strict`, the browser omits them on the cross-site request. `current_session`
     therefore resolves to `nil` and `device&.usable?` is `false`.
  4. `OidcEndSessionRequest` accepts the no-hint request (`SOURCE_NO_HINT`) with a registered
     `post_logout_redirect_uri`, and `handle_oidc_end_session_request` branches into
     `complete_no_hint_logout_without_op_session!`, which calls `clear_oidc_logout_browser!`.
  5. `clear_oidc_logout_browser!` emits `Set-Cookie` deletion headers for `__Host-access`,
     `__Host-refresh` and `__Host-dbsc` and calls `reset_session` on `__Host-session`. Browsers
     apply `Set-Cookie` deletion/overwrite headers on cross-site responses even when `SameSite=Strict`
     prevented those cookies from being sent on the request.
- **Impact**:
  - Silent client-side Logout CSRF on both App (customer) and Org (staff) Visa OP surfaces without
    user confirmation (server-side tokens are not revoked, but browser OP cookies are deleted).
  - Overwrites Visa's `__Host-session`, destroying in-flight `auth_admission_browser_nonce` or
    pending logout state.
- **Proposed remediation**:
  - Do not call `clear_oidc_logout_browser!` (or emit cookie-clearing `Set-Cookie` /
    `reset_session`) on `GET` when no OP session was presented, especially on cross-site or
    non-document requests.
  - Gate `GET /oidc/logout` on `document_navigation_request? && !speculative_navigation_request?`,
    and require an authenticated confirmation `POST` before mutating cookies or session state.
  - Add regression tests covering cross-site `GET /oidc/logout` (with and without `Sec-Fetch-Site:
    cross-site` and subresource `Sec-Fetch-Dest`) asserting that OP cookies and `__Host-session` are
    not cleared.

### [Low / Defense-in-Depth] XSS-1: CSP `style-src` and `style-src-elem` allow arbitrary `:https` origins (Remediated 2026-11-22)

- **Resolution (2026-11-22)**: Updated `config/initializers/content_security_policy.rb` to remove
  bare `:https` from `style_src` and `style_src_elem`, admitting `:self` plus the explicit
  `config.asset_host` origin when configured (alongside existing per-request nonces).

- **Location**: `config/initializers/content_security_policy.rb:89, 96`
- **Observed behavior**: `policy.style_src(:self, :https)` and `policy.style_src_elem(:self, :https)`
  are configured alongside per-request nonces (`content_security_policy_nonce_directives`). In CSP
  Level 3, host/scheme allowlists in `style-src` / `style-src-elem` remain active even when a nonce
  is present.
- **Impact**: Defense-in-depth gap only (no HTML injection sink was found). If HTML injection were
  introduced later, external stylesheets could be loaded from any HTTPS origin to exfiltrate DOM
  values (such as CSRF tokens) via CSS attribute selectors.
- **Proposed remediation**: Restrict `style_src` and `style_src_elem` to `:self` (plus any explicit
  configured asset origin, if needed), removing bare `:https`.

### [Informational] CSRF-2: Surface-level difference in session token enforcement (`Visa` vs `Auth`)

- **Locations**:
  - `app/controllers/application_controller.rb:12`
  - `app/controllers/visa/app/authority_controller.rb:48-49, 76-83`
  - `app/controllers/visa/org/authority_controller.rb:48-49, 77-84`
- **Observation**: `Visa::{App,Org}::AuthorityController` layers
  `require_authenticity_token_for_unsafe_request!` on top of `protect_from_forgery using:
  :header_or_legacy_token, with: :exception`, whereas `Auth::*` relies on `:header_or_legacy_token`
  alone. Safe against cross-site and sibling-subdomain (`same-site`) CSRF; settle parity alongside
  `docs/backlog/2026-11-21-csrf-protection-rethink.md`.

### [Informational] CSRF-3: `InertiaXsrfCookieSuppression` on `ActionController::Base`

- **Location**: `config/initializers/inertia_rails.rb:23-31`
- **Observation**: Prepends `forgery_protection_header_only? => true` solely to suppress
  `inertia_rails`'s JS-readable `XSRF-TOKEN` cookie while `src/inertia/surface.ts:169-177` sends
  `X-CSRF-Token` from `<meta name="csrf-token">` on same-origin requests only. Verified safe.

### [Informational] XSS-2: Verified inline `<script>` elements

- **Locations**:
  - `app/views/auth/app/base_app_telephone_registration_passkeys/show.html.erb:34-85`
  - `app/views/auth/app/sign/in/passkeys/new.html.erb:36-91`
  - `app/views/shared/_browser_ceremony_history_guard.html.erb:2-47`
- **Observation**: All three carry `nonce="<%= content_security_policy_nonce %>"`, contain static
  JavaScript with zero ERB interpolation inside the script body, read server data via HTML-escaped
  `data-*` attributes, and update the DOM exclusively via `.textContent` / `.value`.

## Verified safe baseline controls

- Repository-wide `git grep` confirmed **zero** occurrences of `.html_safe`, `raw(`, `<%==`,
  `render html:`, `render inline:`, `ERB.new`, `javascript_tag`, `simple_format`,
  `dangerouslySetInnerHTML`, `innerHTML`, `outerHTML`, `insertAdjacentHTML`, `document.write`,
  `eval(`, `new Function`, or `javascript:` across `app/`, `lib/` and `src/`.
- `ApplicationController` and all four `BareController` roots declare `protect_from_forgery using:
  :header_or_legacy_token, with: :exception`; `forgery_protection_origin_check = true`; production
  pins `allow_forgery_protection = true` and excludes `text/html` from `Rack::Deflater` (BREACH
  mitigation); CORS is disabled.
- `skip_forgery_protection` is restricted to unauthenticated, rate-limited CSP report intake
  (`app/controllers/concerns/csp_violation_report.rb:17`) and static Service Worker retirement
  (`app/controllers/auth/{app,org}/service_worker_retirements_controller.rb:13`).
- All `ActionController::API` endpoints authenticate via JWS/JWT/DPoP/`client_assertion` rather than
  browser cookies; OmniAuth enforces `POST`-only initiation with Rails CSRF verification, PKCE and
  single-use state comparison.

## Coverage limits

- Read-only static code inspection only; `bin/rails test`, `bin/brakeman` and live browser checks
  were not executed.
- Mounted third-party engines (`Flipper::UI`, `MissionControl::Jobs`, and dev-only `Blazer`,
  `PgHero`, `Rswag`, `Coverband`) were audited at their route/auth boundaries, not inside gem
  internals.
