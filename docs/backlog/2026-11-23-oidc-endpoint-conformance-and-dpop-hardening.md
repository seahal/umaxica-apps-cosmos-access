# OIDC / OAuth Endpoint Conformance, Client Auth `aud`, DPoP, and Discovery Hardening

Status: Open (recorded from read-only code audit on 2026-11-23).
Owner: Access (`visa`).
Baseline: `72009faeee9c67eb0c73d704cbfe77223377d6f9` plus working tree.
Standards: FAPI 2.0 Security Profile (§5.3.2.2), OAuth 2.1 (draft §2.4, §3.2), OIDC Core 1.0 (§2, §3.1.2, §5.3.1, §12.2), OIDC Discovery 1.0 (§3), OIDC RP-Initiated Logout 1.0 (§2, §3), RFC 6749 (§2.3, §3.2, §5.2), RFC 7523 (§3), RFC 8414 (§2), RFC 8693 (§4.1), RFC 9110 (§15.5.2), RFC 9449 (§4.2, §4.3, §5, §7.1, §10.1), OWASP ASVS 5.0 (V3.4, V7.4, V10.4).
Related: [`2026-11-23-oauth-token-grant-and-code-lifecycle.md`](2026-11-23-oauth-token-grant-and-code-lifecycle.md), [`2026-11-21-visa-userinfo-conformance.md`](2026-11-21-visa-userinfo-conformance.md), [`2026-11-22-security-audit-info-hardening.md`](2026-11-22-security-audit-info-hardening.md), [`2026-11-22-security-audit-low-findings.md`](2026-11-22-security-audit-low-findings.md).

## Scope

Consolidates HTTP binding, client-assertion audience/realm isolation, DPoP proof parsing/validation, OAuth error-code conformance, Discovery/ID-token interoperability, and RP-Initiated Logout protocol gaps on Visa endpoints.

## Findings

### 1. [High] Production CSRF Protection Breaks Required `POST` Bindings on `/oauth/userinfo`, `/oidc/logout`, and `/oauth/authorize`
- **Locations**:
  - `app/controllers/visa/app/oauth/userinfos_controller.rb:7, 35-37` & `app/controllers/visa/org/oauth/userinfos_controller.rb:7, 35-37` (inherit `protect_from_forgery` from `BareController` without `skip_forgery_protection`)
  - `app/controllers/visa/app/oidc/logouts_controller.rb:7, 21-23` & `app/controllers/visa/org/oidc/logouts_controller.rb:7, 21-23` (inherit `require_authenticity_token_for_unsafe_request!` and `protect_from_forgery` from `AuthorityController`)
  - `app/controllers/visa/app/oauth/authorizations_controller.rb:7, 34-36` & `app/controllers/visa/org/oauth/authorizations_controller.rb:7, 33-35` (unconditionally call `refuse_direct_authorization!` on `POST`, even with `request_uri`)
- **Mechanism**: Hidden in tests because `allow_forgery_protection` is `false` in `RAILS_ENV=test`. In production, server-to-server `POST /oauth/userinfo` (no `Sec-Fetch-Site`) and cross-origin RP form `POST /oidc/logout` / `POST /oauth/authorize` (`Sec-Fetch-Site: cross-site`) raise `InvalidAuthenticityToken` / `InvalidCrossOriginRequest` (422/403).
- **Required fix**: Exempt bearer/DPoP-authenticated `POST /oauth/userinfo` from browser CSRF (or inherit from API base), support cross-origin RP-initiated `POST /oidc/logout` and `POST /oauth/authorize` (with `request_uri`) safely without breaking Logout CSRF protection (still requiring OP-side CSRF-protected confirmation before mutating cookies/sessions).

### 2. [High] Cross-Endpoint `private_key_jwt` `aud` Confusion (`token_url` Ignored) & Cross-Realm Assertion Acceptance on `/oauth/token`
- **Locations**:
  - `app/values/oidc_client_assertion_jwt.rb:70, 86-100`
  - `app/services/oidc_token_exchange_coordinator.rb:71-96`
  - `app/operations/oidc_token_revoker.rb:72`
  - Callers: `introspections_controller.rb:78-80`, `sensitive_admissions_controller.rb:31-34`, `sensitive_admission_sessions_controller.rb:53-56`, `visa_session_status_response.rb:60-61`, `base_oauth_token_endpoint.rb:46`, `base_oauth_revocation_endpoint.rb:21`
- **Mechanism**:
  - `OidcClientAssertionJwt.verify` ignores its `token_url:` argument and validates only `payload["aud"] == OidcIssuer.for_client(client)` (and rejects single-element array `["<issuer>"]` allowed by RFC 7519/7523/FAPI 2.0). An assertion minted for a low-privilege endpoint (`/oidc/session_status`, `/oauth/introspect`) is cryptographically valid on `/oauth/token` or `/api/v0/sensitive_admissions`.
  - `OidcTokenExchangeCoordinator#authenticated_client?` does not check `OidcIssuer.resource_type_for_client(client) == expected_resource_type` before verifying the assertion (unlike PAR, Introspection, and Revocation), letting cross-realm assertions pass authentication and consume `jti`.
  - `OidcTokenRevoker` and `SensitiveAdmissions*Controller` do not reject `step_up_claims_state != :none`.
- **Required fix**: Enforce realm equality before verification on `/oauth/token`, decide and enforce endpoint-specific `aud` (or explicit FAPI 2.0 issuer-`aud` policy with single-element array support and per-endpoint `typ`/isolation), and reject unexpected `step_up_claims_state` on revocation and sensitive-admission endpoints.

### 3. [Medium] `DpopProofVerifier` 500 Crashes, `htu` Edge Cases, and State Store Mismatches
- **Locations**:
  - `app/lib/dpop_proof_verifier.rb:60-61, 77-88, 94-97, 109, 143, 157, 179-188, 209-227`
  - `app/services/dpop_request_verifier.rb:46`
  - `app/models/client_dpop_proof_state.rb:24, 33`, `app/models/operator_dpop_proof_state.rb:24, 33`
  - `app/models/concerns/dpop_proof_stateable.rb:34`
- **Mechanism**:
  - `decode_unverified` does not check `header.is_a?(Hash)`, `payload.is_a?(Hash)`, or `header["jwk"].is_a?(Hash)` — valid non-object JSON (e.g. `[1]`) triggers unhandled `TypeError`/`NoMethodError` (HTTP 500) on `/oauth/par`, `/oauth/token`, and `/oauth/userinfo`.
  - `htu_matches?` uses `.present?` on `query`/`fragment`, so trailing empty `?` or `#` bypasses rejection; `normalize_uri` does not downcase `uri.host` (RFC 3986 §6.2.2.1); `htm` check accepts lowercase `"post"` and records raw `payload["htm"]` in `DpopJtiReplayGuard.record!`.
  - `DpopRequestVerifier:46` (`token_jkt == proof_result.jkt`) and `DpopProofVerifier:109` (`payload["ath"] == expected_ath`) use `==` instead of `secure_compare`.
  - `ClientDpopProofState`/`OperatorDpopProofState` validate `jti` uniqueness scoped to `:jkt`, while the DB unique index is global; `issue_nonce!` stores unnormalized `htu.to_s`.
- **Required fix**: Guard JSON types cleanly (return invalid proof, never 500), reject non-nil `query`/`fragment` (`!uri.query.nil? || !uri.fragment.nil?`), downcase host in `normalize_uri`, require exact uppercase `htm`, use `secure_compare` for `jkt`/`ath`, and align `htu` normalization and DB/model uniqueness scope.

### 4. [Medium] OAuth Endpoint Parameter Validation, Error-Code Conformance, and Code-Existence Oracle
- **Locations**:
  - `app/controllers/concerns/base_oauth_token_endpoint.rb:34-50`
  - `app/controllers/concerns/base_oauth_revocation_endpoint.rb:34-52`
  - `app/controllers/concerns/base_oauth_pushed_authorization_request_endpoint.rb:19-77`
  - `app/controllers/visa/introspections_controller.rb:41-44`
  - `app/services/oidc_authorization_code_redemption_service.rb:61-67, 118-139`
  - `app/services/oidc_token_exchange_coordinator.rb:38-40`
  - `app/controllers/concerns/oidc_op_endpoint.rb:65-95`
- **Mechanism**:
  - `/oauth/token` and `/oauth/revoke` lack `application/x-www-form-urlencoded` enforcement, duplicate-parameter rejection, query-string credential rejection, and dual-client-auth rejection (`Authorization` header alongside `client_assertion`; also missing on `/oauth/par`).
  - Code redemption validates DPoP before checking code expiry/redemption/client/PKCE, creating a code-existence/DPoP-binding oracle and writing nonce rows for dead codes; DPoP failures return `invalid_request` instead of `invalid_dpop_proof` (RFC 9449 §5).
  - Unsupported `grant_type` returns `invalid_request` instead of `unsupported_grant_type` (RFC 6749 §5.2).
  - `Bearer` token sent to `/oauth/userinfo` returns `400 invalid_request` instead of `401 Unauthorized` with `WWW-Authenticate: DPoP error="invalid_token", algs="PS256"` (RFC 9449 §7.1); all `WWW-Authenticate: DPoP` challenges omit `algs="PS256"`.
  - PAR, Introspection, and Revocation emit `401 Unauthorized` on `private_key_jwt` `invalid_client` without a `WWW-Authenticate` header (RFC 9110 §15.5.2; RFC 6749 §5.2 specifies `400` for body client auth).
  - Introspection checks `token.nil?` instead of `token.blank?`, returning `200 {"active":false}` on `token=`.

### 5. [Medium] Discovery Metadata & Client Registration Drift vs Actual Implementation
- **Locations**:
  - `app/values/oidc_discovery_document.rb:24-25, 40-50`
  - `app/services/oidc_authorization_code_redemption_service.rb:9-25, 310`
  - `app/values/oidc_client_stores_static_client_store.rb:28-81`
- **Mechanism**:
  - Discovery advertises `scopes_supported: ["openid", "profile", "email"]`, yet code redemption rejects any scope set other than exact `["openid"]` and UserInfo returns `{ sub: ... }` only.
  - `OidcAuthorizationCodeRedemptionService.enabled_client?` hardcodes only `base-app-ww` and `base-org-ww`, failing `/oauth/token` with `unauthorized_client` for all 7 other registered RPs even though PAR and interactive authorization succeed.
  - Discovery omits `introspection_endpoint_auth_signing_alg_values_supported`, `revocation_endpoint_auth_signing_alg_values_supported`, `claims_parameter_supported`, and `acr_values_supported`.

### 6. [Medium/Low] RP-Initiated Logout, ID Token Claims, and `acr_values` Interop Gaps
- **Locations**:
  - `app/controllers/concerns/sign_oidc_logout.rb:79-82, 278-283, 522-524`
  - `app/services/oidc_end_session_request.rb:30-36`
  - `app/values/security_jwt_oidc_id_token_codec.rb:7, 56, 82, 99-100`
  - `app/services/oidc_token_exchange_coordinator.rb:338-354`
  - `app/resolvers/oidc_authorize_request_resolver.rb:177-229`
  - `app/services/oidc_pushed_authorization_request_coordinator.rb:33-36, 71-73, 140-153`
- **Mechanism**:
  - Valid `id_token_hint` + registered `post_logout_redirect_uri` after OP session expiry returns `403` instead of completing logout and redirecting (contradicting `allow_expired: true` and `no_hint` handling).
  - `validate_authentication_claims!` rejects step-up ID tokens (`acr: ".../reauthentication"`) as `id_token_hint`.
  - Logout does not reject duplicate parameters, rewrites registered `post_logout_redirect_uri` queries via `parse_nested_query`/`to_query`, and omits `Clear-Site-Data` on completion.
  - ID tokens emit unregistered JOSE `typ: "id-token+jwt"`, duplicate `typ` in payload, and string `act` (conflicts with RFC 8693 §4.1 JSON object); refreshed ID tokens include `nonce` (OIDC Core §12.2 SHOULD NOT) and omit `authentication_epoch`.
  - Voluntary `acr_values` without proprietary `STEP_UP_CLAIMS` is rejected; `UnmetAuthenticationRequirements` is rewritten to `invalid_request` on PAR. The PAR requirement for a `dpop_jkt` form field when a `DPoP` header is supplied, and the mandatory `state`/`nonce` checks, were resolved in the 2026-11-25 FAPI 2.0 PAR optional-parameter slice. Non-step-up `claims` handling remains open in its dedicated backlog ticket.

## Acceptance Criteria

- Production-like CSRF-enabled tests verify `POST /oauth/userinfo`, cross-origin `POST /oidc/logout`, and `POST /oauth/authorize` (with `request_uri`) work without regressing Logout CSRF protection.
- Cross-realm assertions fail client authentication on `/oauth/token` without consuming `jti`, and `aud` enforcement matches documented endpoint policy.
- Malformed non-object DPoP proofs return `400 invalid_dpop_proof` (never 500); `htu`/`htm`/`ath`/`jkt` checks pass RFC 9449 edge-case tests.
- `/oauth/token`, `/oauth/revoke`, `/oauth/par`, and `/oauth/introspect` enforce strict form Content-Type, duplicate-parameter rejection, single client-auth method, and RFC-compliant error codes/HTTP statuses.
- Discovery metadata matches actual supported scopes, algorithms, and enabled clients.
