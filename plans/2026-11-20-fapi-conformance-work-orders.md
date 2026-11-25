# FAPI 2.0 / OAuth 2.0 / OIDC Conformance — Work Orders for Codex (2026-11-20)

Policy (owner, 2026-11-20): **keep the current architecture.** Access (Visa as OP) and Governance
(Base as RP) are reshaped in place until they satisfy OAuth 2.0, FAPI 2.0 Security Profile Final and
OpenID Connect 1.0. No new services, no rewrite of the overall flow, no change to the browser
front-channel / cookie / DBSC design.

Sources of decisions (read before starting):

- [`plans/2026-11-20-fapi-oidc-conformance-gap-review.md`](2026-11-20-fapi-oidc-conformance-gap-review.md)
  — findings A1-A8, G1-G3 and every owner decision of 2026-11-20.
- [`docs/backlog/2026-11-20-shared-fapi-rp-client.md`](../docs/backlog/2026-11-20-shared-fapi-rp-client.md)
  — "Visa tokens stay on the RP server".
- Specifications: FAPI 2.0 Security Profile (Final, 2025-02-22) sections 5.2-5.4; RFC 9126, 9449
  (section 5 for refresh tokens), 7636, 9207, 7523; OpenID Connect Core 1.0 and Discovery 1.0.

This file has three parts: the shared contract both repositories implement, the Access prompt and
the Governance prompt. The Governance prompt is also stored in that repository as
`plans/2026-11-20-fapi-conformance-work-order.md`.

---

## Part 1 — Shared contract (both repositories must match)

| #   | Contract                                                                                                                                                                                                                                                   | Visa (Access)                                                                             | Base (Governance)                                                    |
| --- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------- | -------------------------------------------------------------------- |
| C1  | Client authentication is `private_key_jwt` only. The assertion carries `iss`, `sub` (= `client_id`), `aud`, `jti`, `exp`, `iat`; **no custom payload `typ` claim**. `aud` is Visa's issuer identifier as a **string**.                                     | Accept only that; reject an `aud` array or any other value; do not require `typ`.         | Send exactly that.                                                   |
| C2  | Every authorization request goes through PAR (`request_uri` only at the authorization endpoint).                                                                                                                                                           | Refuse any authorization request without a PAR `request_uri`, for every client and realm. | Use PAR for sign-in and for step-up.                                 |
| C3  | DPoP is mandatory at PAR binding (`dpop_jkt`), token issuance (code and refresh) and every use of a Visa access token (userinfo, sensitive admission APIs). Bearer tokens are never issued or accepted for OAuth clients.                                  | Enforce.                                                                                  | Send DPoP everywhere it talks to Visa.                               |
| C4  | Refresh tokens are not rotated. A refresh needs client authentication and a valid DPoP proof; the new access token is bound to that proof's key; the refresh token is bound by client authentication, not by the original `dpop_jkt` (RFC 9449 section 5). | Implement.                                                                                | Accept and store refresh tokens server-side; refresh with C1 + DPoP. |
| C5  | Visa tokens stay on the RP server; browsers and apps get only the RP's own session cookie.                                                                                                                                                                 | —                                                                                         | Keep as today.                                                       |
| C6  | Endpoints are read from Visa's discovery document, and the document's `issuer` must equal the configured issuer.                                                                                                                                           | Discovery stays accurate.                                                                 | Read endpoints from discovery; no hard-coded paths.                  |
| C7  | Step-up re-authentication is a PAR request with `prompt=login` and the essential `acr` claim (`https://visa.umaxica.app/acr/reauthentication`).                                                                                                            | Accept step-up on the PAR path.                                                           | Send step-up through PAR.                                            |
| C8  | No public clients.                                                                                                                                                                                                                                         | Remove public-client support.                                                             | —                                                                    |

---

## Part 2 — Prompt for Codex in `umaxica-apps-cosmos-access`

```text
Reshape Visa (Access OP) so that it satisfies OAuth 2.0, FAPI 2.0 Security Profile Final and
OpenID Connect 1.0, keeping the current architecture. Do not redesign flows, add services, or touch
the browser cookie/DBSC design or the Auth/Visa screens.

Read first: AGENTS.md (and the rules it routes to for every path you touch), DESIGN.md,
plans/2026-11-20-fapi-conformance-work-orders.md (Part 1 is the contract you must match),
plans/2026-11-20-fapi-oidc-conformance-gap-review.md (findings and owner decisions),
adr/first-party-sign-out-op-commit-and-backchannel-logout-for-separated-rp-stores.md.

Work items (one commit per item is fine; do not push):

A1/C1  app/values/oidc_client_assertion_jwt.rb: stop requiring the payload `typ` claim. Accept
       `aud` only when it is a String equal to the issuer (reject arrays and token-endpoint URLs).
       Keep jti single use, iat/exp checks and the 30 s future allowance.
A4/C2  Remove the non-PAR authorization path (OidcAuthorizationStart branch of /oauth/authorize for
       App and Org). Any request without a PAR request_uri is refused for every client.
A5     Make the PAR path, including BaseFapiSilentAuthorization (prompt=none), serve every
       registered first-party RP, not only Base (BaseAuthAdmissionCoordinator.base_fapi_authorization_parent?).
C7     Accept step-up on the PAR path: prompt=login with the essential acr claim; remove the
       branch that always refuses step_up_requested. Keep acr in the ID Token.
A8/C3  DPoP mandatory: PAR must bind dpop_jkt; token issuance must refuse requests without a DPoP
       proof and never return token_type "Bearer"; OidcAccessTokenAuthenticator must refuse tokens
       without cnf.jkt and Bearer scheme on userinfo and the sensitive admission APIs.
       Do NOT change the optional DPoP check on the Visa browser session
       (OpBrowserSessionRequest#browser_refresh_dpop_allowed?, OpBrowserSessionResolver): the owner
       keeps it as is for future use.
A3/C4  app/operations/oidc_refresh_token_issuer.rb and oidc_token_exchange_coordinator.rb: stop
       rotating OAuth refresh tokens; refresh requires client authentication and a valid DPoP
       proof; bind the new access token to that proof; remove the pin to the original dpop_jkt in
       validate_refresh_dpop_proof. The browser cookie refresh (/edge/v0/token/refresh) keeps its
       rotation unchanged. Record the revision of D-25 for OAuth clients in the governing ADR.
A7/C8  Remove public-client support (token_endpoint_auth_method "none", public_client? in
       app/values/oidc_client_registry.rb, and any unauthenticated client path); a client
       without private_key_jwt cannot be registered.
Discovery  Keep app/values/oidc_discovery_document.rb consistent with the result (PAR required,
       private_key_jwt only, DPoP algs, S256, iss parameter). Advertise nothing you do not enforce.

Already conformant — do not regress: PKCE S256, RFC 9207 iss, 60 s authorization codes, nonce
length limit, PS256-only signing, DPoP nonces, response_type=code only.

Tests: for each item, success, refusal and the boundary (aud string vs array; DPoP present vs
absent vs wrong key; refresh with a new DPoP key succeeds; non-PAR request refused; prompt=none
signed-in vs signed-out; step-up via PAR). Follow generic/testing.mdc. Run bin/rubocop and the
affected tests; report pre-existing failures separately.

Out of scope: Back-Channel Logout delivery, Visa logout screens, press/sphere, shared RP client
extraction, staging, running the conformance suite.

Report: per item what changed, tests run with results, anything left and why. Preserve unrelated
uncommitted work in the worktree.
```

---

## Part 3 — Prompt for Codex in `umaxica-apps-cosmos-governance`

```text
Reshape Base (Governance as RP of Visa) so that it satisfies FAPI 2.0 Security Profile Final client
requirements and OpenID Connect 1.0, keeping the current architecture. Do not redesign the
sign-in flow, the browser session cookie, or Visa's tokens staying on the server.

Read first: AGENTS.md (and the rules it routes to), plans/2026-11-20-fapi-conformance-work-order.md
in this repository, and the shared contract in
../umaxica-apps-cosmos-access/plans/2026-11-20-fapi-conformance-work-orders.md (Part 1).

Work items (do not push):

G1/C6  Read Visa's endpoints (PAR, token, JWKS, end_session) from its discovery document
       (/.well-known/openid-configuration) instead of fixed paths in
       app/values/oidc/acme_service_origin.rb; require the document's issuer to equal the
       configured issuer; cache with a bounded lifetime; fail closed when unavailable.
G3/C1  Client assertions: drop the custom payload typ claim; aud is Visa's issuer as a string.
       Coordinate: this must ship together with Access item A1 or after it.
G2/C4  app/adapters/base_fapi_visa_client.rb: accept refresh_token in the token response, store it
       server-side only (never in a browser cookie), and add refresh with private_key_jwt + DPoP
       (same nonce retry as code exchange). Do not expect rotation; tolerate an unchanged refresh
       token. The DPoP key may rotate without discarding refresh tokens.
C7     Step-up: change app/operations/rp_step_up_start_issuer.rb (used by
       base/{app,org}/verifications_controller.rb) to push the request through PAR with
       prompt=login and the essential acr claim, then redirect with client_id and request_uri only.
Cleanup  Check app/controllers/concerns/oidc_sso_initiator.rb (included by oidc_rp_sign_entry and
       base_fapi_callback): remove any non-PAR authorization request it still issues; remove the
       module if nothing needs it.

Already conformant — do not regress: PAR, PKCE S256, DPoP with use_dpop_nonce retry,
private_key_jwt, iss/state/nonce checks, ID Token verification.

Tests: discovery success, issuer mismatch, unavailable discovery; assertion aud as string; token
response with and without refresh_token; refresh success and DPoP nonce retry; step-up via PAR.
Run bin/rubocop and the affected tests; report pre-existing failures separately.

Out of scope: Back-Channel Logout, sign-out redesign, extracting a shared RP client, press/sphere.

Report: per item what changed, tests run with results, anything left and why. Preserve unrelated
uncommitted work.
```

---

## Order and coordination

1. Access A1 and Governance G3 together (assertion contract), then Access A8 and Governance G2 (DPoP
   and refresh), then the rest in any order.
2. Governance G1 is independent and can run first.
3. When both are done: stand up staging and run the FAPI2 OP and RP plans of the conformance suite
   (owner to define staging).
