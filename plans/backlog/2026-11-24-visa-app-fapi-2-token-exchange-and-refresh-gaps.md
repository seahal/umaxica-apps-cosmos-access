# Fix Visa App FAPI 2.0 Token Exchange and Refresh Gaps

Status: implementation slice completed and covered by local Rails regression tests on 2026-11-24.
The official `fapi2-security-profile-final-test-plan` modules remain unverified, so overall
conformance acceptance stays open.

## Goal

Align `/oauth/token` client identification, authorization code redemption, DPoP error codes, and
confidential-client refresh behavior with FAPI 2.0 Security Profile Final, RFC 7523, and RFC 9449.

## Gaps identified on 2026-11-24

1. **Form `client_id` required alongside `private_key_jwt`**
   - Code: `app/controllers/concerns/base_oauth_token_endpoint.rb:40`,
     `app/services/oidc_token_exchange_coordinator.rb:102-104`.
   - Current behavior: `authenticated_client?` rejects requests when `params[:client_id]` is blank.
   - Official spec and suite: RFC 7523 §2.2 makes form `client_id` optional when `client_assertion`
     is used. `CreateJWTClientAuthenticationAssertionWithIssAudAndAddToTokenEndpointRequest.java`
     sends `client_assertion` and `client_assertion_type` without `client_id`, causing every token
     request in the FAPI 2.0 plan to fail with `invalid_client`.

2. **Hardcoded `base-app-ww` client and `["openid"]`-only scope in code redemption**
   - Code: `app/services/oidc_authorization_code_redemption_service.rb:12-30, 344`.
   - Current behavior: `enabled_client?` only allows `client_id == "base-app-ww"` on the App realm,
     and `transaction_matches_exchange?` requires `transaction.scope.to_s.split.sort == ["openid"]`.
   - Impact: Dedicated conformance test clients (and other registered App RPs) are rejected with
     `unauthorized_client`, and multi-scope requests (such as `openid profile`, advertised in
     Discovery `scopes_supported`) fail with `invalid_grant`.

3. **DPoP error code mismatch on code redemption**
   - Code: `app/services/oidc_authorization_code_redemption_service.rb:134, 146, 155`.
   - Current behavior: Missing, invalid, or mismatched DPoP proofs return `invalid_request` rather
     than `invalid_dpop_proof` (RFC 9449 §5).

4. **Remaining `dpop_jkt` pin on confidential-client refresh and missing `DPoP-Nonce` challenge**
   - Code: `app/operations/oidc_refresh_token_issuer.rb:103, 138-143`,
     `app/services/oidc_token_exchange_coordinator.rb:319-331`.
   - Current behavior: Refresh token rotation is already removed (resolving A3), but
     `OidcRefreshTokenIssuer#dpop_binding_matches?` still pins the refresh token to the original
     `usage.dpop_jkt`, contrary to the 2026-11-20 owner decision and RFC 9449 §5 (confidential
     clients bind refresh tokens via client authentication and may rotate DPoP keys). In addition,
     `validate_refresh_dpop_proof` does not return `use_dpop_nonce` + `DPoP-Nonce` header when a
     stale nonce is sent.

## Work

- Resolve `client_id` from the `client_assertion` `sub` claim when `params[:client_id]` is
  omitted, and reject immediately if `params[:client_id]` is supplied and disagrees with
  `iss`/`sub` (preserving `FAPI2SPFinalEnsureClientIdInTokenEndpoint` behavior).
- Replace the hardcoded `base-app-ww` check in `OidcAuthorizationCodeRedemptionService.enabled_client?`
  with `OidcClientRegistry.par_client?(client, resource_type:)`, and replace the `["openid"]`-only
  check with `client.allowed_scopes` validation (still requiring `"openid"`).
- Return `invalid_dpop_proof` for missing, invalid, or mismatched DPoP proofs at code redemption.
- Remove the `usage.dpop_jkt` pin from `OidcRefreshTokenIssuer` for confidential-client refresh
  while keeping mandatory DPoP proof verification and binding the new access token's `cnf.jkt` to
  the refresh proof's key; return `use_dpop_nonce` with a fresh `DPoP-Nonce` header on
  `nonce_invalid`.
- Add regression tests for `client_id`-omitted `private_key_jwt`, mismatched `client_id` +
  `client_assertion`, non-Base PAR clients, multi-scope (`openid profile`, reversed order),
  `invalid_dpop_proof`, and refresh with a rotated DPoP key.

## Done when

- Token exchange, code redemption, and refresh test suites pass with the new regression cases.
- Official modules `FAPI2SPFinalHappyFlow`, `FAPI2SPFinalEnsureClientIdInTokenEndpoint`,
  `FAPI2SPFinalEnsureOtherScopeOrderSucceeds`, `FAPI2SPFinalDpopNegativeTests`, and
  `FAPI2SPFinalRefreshToken` are unblocked at `/oauth/token`.

Related: [FAPI 2.0 Security Profile Final](2026-11-24-visa-app-fapi-2-security-profile-final.md) ·
[DPoP and PAR conformance gaps](2026-11-24-visa-app-fapi-2-dpop-and-par-conformance-gaps.md)
