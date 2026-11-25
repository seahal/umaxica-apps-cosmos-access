# Certify Visa App for OIDC Basic OP

Status: planned. Compatibility with the official plan must be established before changing the server.

## Goal

Obtain OpenID Foundation Basic OP certification for the Visa App service. Start after
[Config OP](2026-11-24-visa-app-oidc-config-op.md) passes its official plan.

## Work

- Record the Basic OP plan and suite version. Prepare a dedicated test account, client registration,
  supported client authentication and the exact suite callback URI.
- Compare the plan's authorization, token and UserInfo expectations with the current App profile.
  The [historical gap review](../2026-11-20-fapi-oidc-conformance-gap-review.md) identifies direct
  authorization requests and Bearer UserInfo as potential conflicts with mandatory PAR and DPoP.
  Confirm the requirements and current behavior before treating this as an observed failure.
- If the requirements conflict, record the modules and raise a decision on which separately
  configured issuer or deployment can represent the Basic OP certification target. Confirm the
  resulting certification scope with OIDF and record the approved decision before changing any
  security requirement. Preserve the FAPI enforcement baseline.
- Run the official Basic OP plan, including applicable success and error cases. Check code
  exchange, ID token claims and signature, and UserInfo subject consistency where exercised.

## Official plan compatibility review (2026-11-24)

Inspection of the official suite definition (`oidcc-basic-certification-test-plan`,
`OIDCCBasicTestPlan.java`) confirms a structural mismatch with the current Visa App FAPI 2.0
baseline:

- **Client authentication**: `OIDCCBasicTestPlan` hardcodes `ClientAuthType` to
  `client_secret_basic` (nearly all modules, starting with `OIDCCServerTest`) and
  `client_secret_post` (`OIDCCServerTestClientSecretPost`). There is no `private_key_jwt` variant,
  whereas Visa App accepts `private_key_jwt` only (`OidcClientRegistry`,
  `OidcTokenExchangeCoordinator`).
- **Direct authorization without PAR**: Basic OP sends direct GET/POST authorization requests to
  `/oauth/authorize` (`OIDCCServerTest`, `OIDCCEnsurePostRequestSucceeds`,
  `OIDCCResponseTypeMissing`), which Visa App rejects for all clients because PAR is mandatory
  (`OidcAuthorizationStart#refuse_direct_authorization!`).
- **Bearer UserInfo**: `OIDCCUserInfoGet`, `OIDCCUserInfoPostHeader`, and `OIDCCUserInfoPostBody`
  present Bearer access tokens (header or POST body), which Visa App rejects because DPoP is
  mandatory (`OidcOpEndpoint#oauth_userinfo_authorization`).
- **Additional OIDC Core cases**: `OIDCCIdTokenUnsigned` (`alg=none`), generic `acr_values`
  (`OIDCCEnsureRequestWithAcrValuesSucceeds`), and generic `claims` (`OIDCCClaimsEssential`) also
  conflict with Visa App's current strict policy.

Keep the current policy: do not weaken PAR, DPoP, or `private_key_jwt`. Obtain the official plan
outcome first, then make an explicit scope decision between certifying OIDC behavior via
`FAPI2SP OP OpenID Connect` or standing up a separately configured issuer for Basic OP.

## Measurement status

Deferred on 2026-11-24. The official suite browser session was unavailable and its plan
API returned HTTP 401 without authentication. No official modules were run. Public
Discovery and JWKS returned HTTP 200. The authenticated UserInfo measurement is tracked
[separately](2026-11-24-visa-app-userinfo-dpop-verification.md).

Resume with an authenticated suite session, a registered Visa App test client and
suite callback, and a test user. Run the current App configuration with mandatory PAR
and PS256. Use the actual module outcomes to decide whether a compatibility change
is needed.

## Advertised App prompt values

Verify all three values advertised by Visa App using a registered test client and PAR.
The deployed end-to-end behavior is pending measurement.

- `none`: An eligible Visa session returns a code without interaction. With no usable
  session, expect `login_required` at the registered callback without a sign-in screen.
- `login`: An existing Visa session still leads to an interactive sign-in.
- `create`: The request starts the App account creation flow.

Record the tested release, browser outcome and callback result for each case. Track
these as App behavior checks and use the official Basic OP plan to establish which
cases are required for certification.

## Done when

- The agreed Basic OP certification target is documented and all required modules finish successfully.
- The final log ZIP and any requested browser evidence are recorded with suite and release versions.
- The Basic OP submission is accepted and its certification listing is recorded.

[OIDF OIDC OP testing](https://openid.net/certification/connect_op_testing/) ·
[OIDC Core 1.0](https://openid.net/specs/openid-connect-core-1_0.html)
