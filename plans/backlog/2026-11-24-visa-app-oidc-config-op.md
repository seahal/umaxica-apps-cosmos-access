# Certify Visa App for OIDC Config OP

Status: official Config OP plan passed on the development issuer on 2026-11-25 and again on
2026-11-27. Submission, the log ZIP, and a production signing key remain.

## Reconciliation (2026-12-03)

| Item                                | Class                          | Current fact                                                                                                                                                                                                                                               |
| ----------------------------------- | ------------------------------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Official Config OP module           | Done on the development issuer | PASSED, 36 success. Logs `imkcAzuAGlBCDwc` (2026-11-25) and `aCotMyM6dDTYRcP` (2026-11-27 recheck). Evidence: [2026-11-25](../../evidence/2026-11-25-oidf-conformance-run-K7Q2.md), [2026-11-27](../../evidence/2026-11-27-oidf-fapi2-happy-flow-P7K3.md). |
| Discovery and JWKS reachability     | Done for that run              | The suite fetched the App issuer over HTTPS. The live `kid` at the time of the earlier review was `development-visa-app-ps256-a`.                                                                                                                          |
| Advertised scopes versus redemption | Done in the later FAPI run     | The 2026-11-24 review saw redemption limited to `openid`. The FAPI plan later passed `ensure-other-scope-order-succeeds` style coverage through the finished plan (0 FAILED).                                                                              |
| Log ZIP, production key, submission | Manual                         | Not done. Implementation tests are not certification evidence.                                                                                                                                                                                             |

## Goal

Obtain OpenID Foundation Config OP certification for the App issuer `https://visa.umaxica.app`. This
is the first step in the [certification plan](2026-11-24-visa-app-certification-plan.md).

## Work

- Record the Access release, App issuer, official suite version and Config OP test plan.
- Verify that the suite can fetch the App discovery document and advertised JWKS over HTTPS.
- Check exact issuer matching, endpoint URLs, supported capabilities and published signing keys.
  Confirm the public routes through the deployed edge and Tunnel, and verify that advertised values
  describe the App issuer's behavior.
- Run the official Config OP plan. Record each module's outcome and resolve failures before
  rerunning.

## First official run

1. Open the [OpenID Conformance Suite](https://www.certification.openid.net/) and select the OIDC
   Config OP plan. Set the issuer to `https://visa.umaxica.app` and record the plan URL.
2. Check the issuer's [Discovery JSON](https://visa.umaxica.app/.well-known/openid-configuration)
   and [JWKS](https://visa.umaxica.app/.well-known/jwks.json). Use the
   [App Checker](https://jp.umaxica.app/checker) to triage connectivity and metadata issues.
3. Run the plan and record each module outcome, warnings and the tested release. Use the official
   result to determine the next fix and retain a reference to the rerun.

### Signing algorithm implementation update (2026-11-24)

The local implementation now supports `PS256` and optional `RS256` for Visa ID Tokens and
Back-Channel Logout Tokens only. All nine first-party RP clients explicitly request `PS256`; an
external client that omits `id_token_signed_response_alg` defaults to `RS256`. Discovery advertises
`RS256` only when that realm has a valid active RS256 signing key. Client assertions remain
PS256-only, and FAPI clients continue to request PS256.

The live App Discovery and JWKS observations below predate this implementation and the RS256 keys
have not been configured or deployed. The current live App endpoint therefore still needs to be
checked after a reviewed deployment. The Config OP result remains uncollected; implementation and
local regression tests alone are not certification evidence.

### Additional 2026-11-24 review observations

- Public `GET https://visa.umaxica.app/.well-known/openid-configuration`,
  `/.well-known/oauth-authorization-server`, and `/.well-known/jwks.json` all returned HTTP 200 JSON
  over HTTPS with exact `issuer: "https://visa.umaxica.app"`.
- Live JWKS returned one RSA `PS256` signing key with `kid: "development-visa-app-ps256-a"`. Verify
  the deployed keyset and environment naming boundary before certification submission.
- Discovery advertises `scopes_supported: ["openid", "profile", "email"]`, whereas current code
  redemption restricts `scope` to `["openid"]` (tracked in
  [token exchange and refresh gaps](2026-11-24-visa-app-fapi-2-token-exchange-and-refresh-gaps.md)).
  Config OP validates metadata syntax only, but advertised capabilities should match runtime
  behavior.

## Done when

- All required Config OP modules finish successfully and any warnings are reviewed.
- The final log ZIP and its suite version, Access release and issuer are recorded.
- The Config OP submission is accepted and its certification listing is recorded.

[OIDF OIDC OP testing](https://openid.net/certification/connect_op_testing/) ·
[OIDC Discovery 1.0](https://openid.net/specs/openid-connect-discovery-1_0.html)
