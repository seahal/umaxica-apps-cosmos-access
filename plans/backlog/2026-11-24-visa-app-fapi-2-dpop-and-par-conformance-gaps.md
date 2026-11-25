# Fix Visa App FAPI 2.0 DPoP and PAR Conformance Gaps

Status: `dpop_jkt`, `state`, and `nonce` PAR conformance is implemented locally on 2026-11-25,
including omitted-value persistence, token-endpoint DPoP binding, optional ID Token nonce handling,
and the long-nonce boundary. The DPoP JWK size and optional-attribute finding is covered by prior
passing Rails regression tests. The non-step-up `claims` work and official suite execution remain
open.

## Goal

Resolve the DPoP proof JWK validation and PAR/authorization parameter constraints that currently
reject valid FAPI 2.0 Security Profile Final requests, including `FAPI2SPFinalHappyFlow`.

## Gaps identified on 2026-11-24

1. **DPoP JWK RSA key size and optional public parameters**
   - Code: `app/lib/dpop_proof_verifier.rb:14-17, 164-177`.
   - Current behavior: `MIN_RSA_BITS = 3072`, and `rsa_public_jwk?` only allows `e`, `kty`, `n`,
     and optional `kid`.
   - Official spec and suite: FAPI 2.0 Final §5.4.1 requires RSA >= 2048 bits. The official suite's
     `AbstractGenerateKey.java:18, 34-35` generates 2048-bit RSA keys for `PS256`, and
     `CreateDpopHeader.java:24` includes `use: "sig"` and `alg: "PS256"` in the public `jwk`
     header. Every DPoP proof from the suite is currently rejected with `invalid_jwk`.

2. **Mandatory `dpop_jkt`, `state`, and `nonce` at PAR**
   - Code: `app/services/oidc_pushed_authorization_request_coordinator.rb:33-38`,
     `app/resolvers/oidc_authorize_request_resolver.rb:166-169`,
     `app/lib/oidc_id_token_issuer.rb:32`,
     `app/values/security_jwt_oidc_id_token_codec.rb:80`.
   - Current behavior: PAR requires `dpop_jkt`, `state`, and `nonce` unconditionally (`MAX_NONCE_BYTES = 64`),
     and ID token issuance raises if `nonce` is blank.
   - Official spec and suite:
     - RFC 9449 §10 makes `dpop_jkt` optional at PAR; `FAPI2SPFinalHappyFlow` omits `dpop_jkt` at
       PAR, and `FAPI2SPFinalEnsureDpopProofAtParEndpointBindingSuccess` sends a `DPoP` header at
       PAR without `dpop_jkt`.
     - `FAPI2SPFinalEnsureAuthorizationRequestWithoutStateSuccess` omits `state`.
     - `FAPI2SPFinalEnsureAuthorizationRequestWithoutNonceSuccess` omits `nonce`, and
       `FAPI2SPFinalEnsureAuthorizationRequestWithLongNonce` sends a nonce longer than 64 bytes.

3. **Non-step-up `claims` parameter rejected at PAR**
   - Code: `app/resolvers/oidc_authorize_request_resolver.rb:177-206`.
   - Current behavior: Any `claims` JSON other than Umaxica's canonical step-up `acr`/`auth_time`
     payload is rejected.
   - Official suite: `FAPI2SPFinalTestClaimsParameterIdentityClaims` sends standard OIDC identity
     claims requests.

## Work

- Update `DpopProofVerifier` to accept RSA >= 2048 bits (`MIN_RSA_BITS = 2048`) and optional
  public JWK attributes `use` (only `"sig"`) and `alg` (only `"PS256"`), while continuing to
  reject private key parameters and unsupported algorithms.
- Make `dpop_jkt` optional at PAR:
  - If both `dpop_jkt` and `DPoP` header are present, require their thumbprints to match.
  - If only `DPoP` header is present, persist its thumbprint in PAR context and enforce it at
    token exchange.
  - If neither is present at PAR, allow binding at the token endpoint to the DPoP proof key used
    for code redemption.
- Support omitted `state` and omitted `nonce` across PAR, authorization transaction persistence,
  callback redirects (omit `state` when absent), and ID token issuance (omit `nonce` claim when
  absent). Review `MAX_NONCE_BYTES` against `FAPI2SPFinalEnsureAuthorizationRequestWithLongNonce`.
- Handle non-step-up `claims` requests safely without weakening Umaxica's explicit step-up
  binding rules.
- Add unit and integration tests covering boundary values (2048-bit vs <2048-bit RSA, optional
  `use`/`alg` vs disallowed attributes, PAR with `dpop_jkt` only / `DPoP` header only / both /
  neither, omitted `state`/`nonce`, and mismatch rejections).

## Done when

- Targeted Ruby test suites pass for `DpopProofVerifier`, PAR coordinator, authorize resolver,
  code redemption, and ID token issuance.
- `FAPI2SPFinalHappyFlow`, `FAPI2SPFinalEnsureDpopProofAtParEndpointBindingSuccess`,
  `FAPI2SPFinalEnsureAuthorizationRequestWithoutStateSuccess`, and
  `FAPI2SPFinalEnsureAuthorizationRequestWithoutNonceSuccess` no longer fail at PAR or DPoP JWK
  validation.

Related: [FAPI 2.0 Security Profile Final](2026-11-24-visa-app-fapi-2-security-profile-final.md) ·
[Token exchange and refresh gaps](2026-11-24-visa-app-fapi-2-token-exchange-and-refresh-gaps.md)
