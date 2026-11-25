# Verify Visa App UserInfo with DPoP

Status: deferred. The authenticated request remains unmeasured.

## Observed on 2026-11-24

A public GET to `https://visa.umaxica.app/oauth/userinfo` without authentication returned
HTTP 401 with `WWW-Authenticate: DPoP`. Retain the existing unauthenticated response.
Access's UserInfo authentication checks the DPoP authorization scheme (case-insensitive), the
token's `cnf.jkt` binding, `ath` and `jti` replay protection, a proof for the HTTP method and URL,
and an active `OpAppGrant` on the writer database, returning JSON `{"sub": "..."}`.

## FAPI 2.0 protected resource suitability

Code review confirms `https://visa.umaxica.app/oauth/userinfo` can serve as `resource.resourceUrl`
for `fapi2-security-profile-final-test-plan` (`plain_fapi` + `openid_connect` + `dpop`), subject
to:

- Fixing `DpopProofVerifier` to accept 2048-bit RSA DPoP keys and optional `use`/`alg` JWK fields
  ([DPoP and PAR conformance gaps](2026-11-24-visa-app-fapi-2-dpop-and-par-conformance-gaps.md)).
- Completing the authenticated GET 200 measurement below.
- Checking whether `Authorization: Bearer` should return HTTP 401 instead of HTTP 400
  ([OIDC security boundary follow-ups](2026-11-24-visa-app-oidc-security-boundary-followups.md)).

## Resume when

A dedicated Visa App test client and test user are available. Complete the normal
sign-in flow and call UserInfo with the issued DPoP-bound access token and a proof for
GET. Record the HTTP status and whether the returned subject matches the ID token
subject. Record results without logging token or proof values.

Related: [Basic OP certification](2026-11-24-visa-app-oidc-basic-op.md).
