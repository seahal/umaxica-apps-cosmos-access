# FAPI 2.0 / OAuth 2.0 / OIDC Conformance Gap Review — Access and Governance (2026-11-20)

Static review by Claude for the owner and Codex. Code and specifications were read; the OpenID
conformance suite was **not** run. Confidence levels are the reviewer's judgement from reading.
Access was read at the `hotfix` worktree on 2026-11-20 (after `f8c8a7368`), Governance at
`a2abecea4`; both had uncommitted work by others that may change these findings.

Verdict: neither the Access OP nor the Governance (Base) RP is expected to pass certification as it
stands.

## Specifications and certification

| Subject                                                                                  | Source                                                                                                | Status                                                                                             |
| ---------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------- |
| FAPI 2.0 Security Profile                                                                | <https://openid.net/specs/fapi-security-profile-2_0.html>                                             | Final, 2025-02-22; sections 5.2-5.4 read in full                                                   |
| OpenID Connect Core 1.0, Discovery 1.0, RP-Initiated Logout 1.0, Back-Channel Logout 1.0 | <https://openid.net/specs/>                                                                           | Final; the logout specs read in full on 2026-11-20, Core and Discovery checked point by point only |
| OAuth 2.0 and extensions                                                                 | RFC 6749, RFC 9126 (PAR), RFC 9449 (DPoP), RFC 7636 (PKCE), RFC 9207 (`iss`), RFC 9700 (Security BCP) | —                                                                                                  |

- OpenID Foundation certifies FAPI 2.0 Security Profile Final (available since 2025-07) and OIDC
  profiles; there is no certification of OAuth 2.0 itself. OAuth 2.0 behaviour is tested inside the
  FAPI 2.0 plans.
- Applicable plans: Access as "FAPI2 Security Profile Final OP" with `private_key_jwt` and DPoP,
  OpenID Connect variant; Governance (Base) as "FAPI2 RP". Suite:
  <https://github.com/openid-certification/conformance-suite>; process:
  <https://openid.net/certification/certification-fapi_op_testing/>; available variants:
  <https://openid.net/certification-database-dump/>.
- The OIDC "Basic OP" plan assumes non-PAR authorization requests and Bearer access tokens at
  userinfo. Access issues only DPoP-bound tokens, so that plan cannot pass by design; OIDC behaviour
  should be certified through the FAPI2 OP plan's OpenID Connect variant.

## Access (OP): expected failures

| #   | Finding                                                                                                                                                                                                                              | Evidence                                                                                                     | Confidence                                                        |
| --- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------ | ----------------------------------------------------------------- |
| A1  | Client assertions must carry a custom payload claim `typ: "oidc-client-assertion+jwt"`. Suite clients do not send it, so every token request fails and almost every test fails. Neither OIDC Core section 9 nor RFC 7523 defines it. | `app/values/oidc_client_assertion_jwt.rb` (`required_claims` includes `typ`; `payload["typ"] == TOKEN_TYPE`) | High                                                              |
| A2  | A client assertion whose `aud` is an array containing the issuer is accepted. FAPI requires accepting only the issuer identifier as a string.                                                                                        | ruby-jwt `verify_aud` accepts an array containing the value; FAPI 5.3.2.1-8                                  | Medium-high                                                       |
| A3  | Refresh tokens rotate on every use (D-25). FAPI: shall not use refresh token rotation except in extraordinary circumstances.                                                                                                         | `app/operations/oidc_refresh_token_issuer.rb`; FAPI 5.3.2.1-9                                                | Violation certain; whether the suite fails or warns is unverified |
| A4  | PAR is enforced only for the Base client although discovery advertises `require_pushed_authorization_requests: true` for all; other clients can authorize without PAR.                                                               | `app/controllers/concerns/oidc_authorization_start.rb` line 18; FAPI 5.3.2.2-3                               | High if other clients are registered                              |
| A5  | `prompt=none` always answers `login_required`, even with a signed-in session (no silent SSO).                                                                                                                                        | `oidc_authorization_start.rb` line 26; OIDC Core 3.1.2.1                                                     | High for the OpenID Connect tests                                 |
| A6  | The end-to-end authorization flow may not be open: on 2026-11-12 sign-in entry and code issuance still answered 503; `acr_values` step-up requests are always refused.                                                               | `plans/2026-11-12-handoff.md`; `step_up_requested` branch                                                    | Current state unverified                                          |
| A7  | Public clients (`token_endpoint_auth_method: none`) can be registered. FAPI allows only confidential clients.                                                                                                                        | `app/values/oidc_client_registry.rb`; FAPI 5.3.2.1-3                                                         | Medium; depends on actual registrations                           |

Already conformant (by reading): PAR and its advertisement; PKCE S256 only; DPoP with PS256, server
nonces and `dpop_jkt`; `private_key_jwt` only at the token endpoint; RFC 9207 `iss`; authorization
codes limited to 60 seconds by model validation; nonce length limit; 30-second future clock
allowance (within FAPI's accept-10 / reject-over-60 window); PS256-only JWT signing.

## Governance (Base RP): expected failures

| #   | Finding                                                                                                                                                                                            | Evidence                                                                                | Confidence |
| --- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------- | ---------- |
| G1  | OP endpoints are fixed paths (`/oauth/par`, `/oauth/token`, `/.well-known/jwks.json`) built from a configured origin, not read from the discovery document. The suite's OP uses its own endpoints. | `app/values/oidc/acme_service_origin.rb`; FAPI 5.3.3.1-9 to 11                          | High       |
| G2  | A token response containing `refresh_token` is treated as an error. FAPI requires clients to support refresh tokens and their rotation.                                                            | `app/adapters/base_fapi_visa_client.rb` (`!body.key?("refresh_token")`); FAPI 5.3.3.1-6 | High       |
| G3  | Client assertions carry the custom `typ` claim. Harmless against the suite (extra claims are ignored), but must change together with A1.                                                           | `app/adapters/base_fapi_visa_client.rb`                                                 | Low        |

Already conformant (by reading): PAR, PKCE, DPoP including the `use_dpop_nonce` retry,
`private_key_jwt`, `iss` check, nonce check.

## Proposed order

1. A1 and G1: without them the suite cannot even start a flow.
2. A2, A4, A5, G2: high-confidence failures.
3. A3: reverses decision D-25 and needs an owner decision.
4. Run the conformance suite locally or in staging to confirm these findings.

## Owner decisions on sender constraint (2026-11-20)

- FAPI 2.0 certification is required. Sender constraint uses DPoP; mTLS is avoided.
- DPoP is used only where FAPI requires it: the RP server talking to Visa (PAR, token endpoint for
  code exchange and refresh) and resource requests that present a Visa access token (userinfo,
  sensitive admission APIs). Browser and native-app sign-in stays front-channel with cookies and
  DBSC; no DPoP there.
- Consequences:
  - A8 (new finding): Visa issues Bearer tokens when no DPoP proof is sent
    (`app/services/oidc_token_exchange_coordinator.rb`, `token_type` falls back to `"Bearer"`;
    `validate_refresh_dpop_proof` passes unbound refresh tokens; `OidcAccessTokenAuthenticator`
    accepts tokens without `cnf.jkt`). FAPI 5.3.2.1-4/5. Fix: DPoP mandatory for OAuth clients at
    PAR binding, token issuance, refresh and access-token use.
  - The optional DPoP check on the Visa browser session
    (`OpBrowserSessionRequest#browser_refresh_dpop_allowed?`, `OpBrowserSessionResolver` when a root
    or device carries `dpop_jkt`) has no caller sending DPoP in Access, Governance or the edge apps.
    Owner decision (2026-11-20): keep it unchanged for possible future extension; do not remove it,
    do not extend it, and do not require DPoP there. It stays optional.
  - A3 decided (owner, 2026-11-20): OAuth refresh tokens are not rotated (FAPI 5.3.2.1-9), revising
    D-25 for OAuth clients only. A refresh request from an RP to Visa's token endpoint requires
    client authentication (`private_key_jwt`) and a DPoP proof; the new access token is bound to
    that proof's key. The browser cookie refresh (`/edge/v0/token/refresh`) is outside FAPI and
    keeps its rotation. No OAuth client uses refresh today (Base refuses refresh tokens, Sphere is
    not connected), so the change affects no current user.
  - A3 detail decided (owner, 2026-11-20): follow RFC 9449 section 5. Refresh tokens of confidential
    clients are bound through client authentication, not the DPoP key. Remove the pin of the refresh
    token to the original `dpop_jkt` in `validate_refresh_dpop_proof`; a refresh still requires a
    valid DPoP proof, and the new access token is bound to that proof's key. An RP may therefore
    rotate its DPoP key without losing its refresh tokens.

## Owner decisions on A4/A5 (2026-11-20)

Correction to A5 above: silent authorization (`prompt=none`) already works on the PAR path
(`app/services/base_fapi_silent_authorization.rb`), which today accepts only the Base client
(`BaseAuthAdmissionCoordinator.base_fapi_authorization_parent?`). The unconditional `login_required`
is on the non-PAR path only (`oidc_authorization_start.rb` line 26).

Decided:

- No authorization without PAR. The non-PAR authorization entry (`OidcAuthorizationStart` path of
  `/oauth/authorize` for App and Org) is removed; a request without a PAR `request_uri` is always
  refused. This resolves A4.
- The PAR path, including silent authorization, serves every registered first-party RP, not only
  Base. This resolves A5.
- Step-up re-authentication moves to PAR. Today Governance's
  `app/operations/rp_step_up_start_issuer.rb` (called from
  `base/{app,org}/verifications_controller.rb`) sends a non-PAR request with `prompt=login` and an
  essential `acr` claim; Access refuses it twice (Base requires PAR; the `step_up_requested` branch
  always refuses), so step-up is not working now. Target: Governance pushes the step-up request
  through PAR (`prompt=login`, `acr`), and Visa accepts step-up on the PAR path.
- Check whether Governance's `app/controllers/concerns/oidc_sso_initiator.rb` (included by
  `oidc_rp_sign_entry` and `base_fapi_callback`) still issues non-PAR requests; remove it if unused.
  Press and Sphere non-PAR code is replaced by the shared RP client
  ([`docs/backlog/2026-11-20-shared-fapi-rp-client.md`](../docs/backlog/2026-11-20-shared-fapi-rp-client.md)).

## Owner decision on A7 (2026-11-20)

Umaxica uses no public clients. Every OAuth client is a confidential RP server holding its
`private_key_jwt` and DPoP keys; browsers and native apps are user agents and never obtain Visa
tokens
([`docs/backlog/2026-11-20-shared-fapi-rp-client.md`](../docs/backlog/2026-11-20-shared-fapi-rp-client.md),
"Visa tokens stay on the RP server"). All nine registered clients use `private_key_jwt` today
(`app/values/oidc_client_stores_static_client_store.rb`). Remove public-client support: the
`token_endpoint_auth_method: "none"` branch and `public_client?` in
`app/values/oidc_client_registry.rb`, and any path that serves a client without authentication;
registration of a client without `private_key_jwt` is refused.
