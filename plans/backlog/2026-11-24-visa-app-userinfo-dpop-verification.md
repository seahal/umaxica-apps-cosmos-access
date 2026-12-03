# Verify Visa App UserInfo with DPoP

Status: exercised by the development FAPI 2.0 plan on 2026-11-27. A standalone status line was not
written; the suite result is the measurement. Bearer UserInfo stays rejected.

## Reconciliation (2026-12-03)

Evidence: [2026-11-27](../../evidence/2026-11-27-oidf-fapi2-happy-flow-P7K3.md).

| Item                                     | Class                                                | Current fact                                                                                                                                                                                                                                                                                                                |
| ---------------------------------------- | ---------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Unauthenticated UserInfo                 | Done                                                 | Public GET without authentication returned HTTP 401 with `WWW-Authenticate: DPoP` on 2026-11-24.                                                                                                                                                                                                                            |
| DPoP JWK size and optional `use` / `alg` | Done for the suite run                               | The FAPI plan's DPoP modules, including `dpop-negative-tests` after the RFC 9449 alignment, finished PASSED.                                                                                                                                                                                                                |
| Authenticated GET 200 and subject match  | Done by the suite                                    | `happy-flow` passed token, UserInfo, and resource checks (170 success, then the finished plan with 0 FAILED). The suite fails those checks when UserInfo is not HTTP 200 or the subject differs from the ID Token. No separate log recorded the status code or the subject value, and tokens were not copied into evidence. |
| `Authorization: Bearer` on a DPoP token  | Done in code; covered by the passing negative module | The follow-up returns HTTP 401 with `WWW-Authenticate: DPoP error="invalid_token"`. `dpop-negative-tests` PASSED (`Fx8FMBWmDv1WZ1U`, 385 success).                                                                                                                                                                          |

## Observed on 2026-11-24

A public GET to `https://visa.umaxica.app/oauth/userinfo` without authentication returned HTTP 401
with `WWW-Authenticate: DPoP`. Retain the existing unauthenticated response. Access's UserInfo
authentication checks the DPoP authorization scheme (case-insensitive), the token's `cnf.jkt`
binding, `ath` and `jti` replay protection, a proof for the HTTP method and URL, and an active
`OpAppGrant` on the writer database, returning JSON `{"sub": "..."}`.

## FAPI 2.0 protected resource suitability

Code review confirms `https://visa.umaxica.app/oauth/userinfo` can serve as `resource.resourceUrl`
for `fapi2-security-profile-final-test-plan` (`plain_fapi` + `openid_connect` + `dpop`), subject to:

- Fixing `DpopProofVerifier` to accept 2048-bit RSA DPoP keys and optional `use`/`alg` JWK fields
  ([DPoP and PAR conformance gaps](2026-11-24-visa-app-fapi-2-dpop-and-par-conformance-gaps.md)).
- Completing the authenticated GET 200 measurement below.
- Checking whether `Authorization: Bearer` should return HTTP 401 instead of HTTP 400
  ([OIDC security boundary follow-ups](2026-11-24-visa-app-oidc-security-boundary-followups.md)).

## Resume when

A dedicated Visa App test client and test user are available. Complete the normal sign-in flow and
call UserInfo with the issued DPoP-bound access token and a proof for GET. Record the HTTP status
and whether the returned subject matches the ID token subject. Record results without logging token
or proof values.

Related: [Basic OP certification](2026-11-24-visa-app-oidc-basic-op.md).
