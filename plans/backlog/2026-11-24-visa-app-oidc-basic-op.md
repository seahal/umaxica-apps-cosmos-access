# Certify Visa App for OIDC Basic OP

Status: blocked on an owner decision. The official Basic OP plan was not run as its own plan. The
same incompatibilities stopped the OIDC logout plans on 2026-11-25. Do not weaken PAR, DPoP, or
`private_key_jwt` to make this plan pass.

## Reconciliation (2026-12-03)

Evidence: [2026-11-25](../../evidence/2026-11-25-oidf-conformance-run-K7Q2.md) findings F1–F3. The
FAPI 2.0 plan's non-PAR module (#25) finished as REVIEW on an error page, which matches the FAPI
policy. Evidence: [2026-11-27](../../evidence/2026-11-27-oidf-fapi2-happy-flow-P7K3.md).

| Item                                                                | Class                                                 | Current fact                                                                                                                                                                          |
| ------------------------------------------------------------------- | ----------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `client_secret_basic` / `client_secret_post`                        | Owner decision                                        | Visa advertises only `private_key_jwt`. The Basic OP and logout plans have no `private_key_jwt` variant. Adding a shared secret would weaken the FAPI client-authentication policy.   |
| Authorization without PAR                                           | Owner decision for Basic OP; correct refusal for FAPI | A non-PAR request does not complete at the registered redirect URI (F1). FAPI module #25 shows the error page and is in REVIEW.                                                       |
| Bearer UserInfo, `alg=none`, generic `acr_values`, generic `claims` | Owner decision                                        | These still conflict with mandatory DPoP and the claims policy. The FAPI plan skipped the claims module because Discovery omits `claims_parameter_supported`.                         |
| Prompt values `none`, `login`, `create`                             | Not separately measured                               | No dedicated prompt matrix was recorded. Do not treat the FAPI plan as that matrix.                                                                                                   |
| Certification target                                                | Owner decision                                        | Choose FAPI 2.0 OpenID Connect as the OIDC certification target, or a separately configured issuer for Basic OP. Confirm the choice with OIDF before changing a security requirement. |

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
- Run the official Basic OP plan, including applicable success and error cases. Check code exchange,
  ID token claims and signature, and UserInfo subject consistency where exercised.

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

Deferred on 2026-11-24. The official suite browser session was unavailable and its plan API returned
HTTP 401 without authentication. No official modules were run. Public Discovery and JWKS returned
HTTP 200. The authenticated UserInfo measurement is tracked
[separately](2026-11-24-visa-app-userinfo-dpop-verification.md).

Resume with an authenticated suite session, a registered Visa App test client and suite callback,
and a test user. Run the current App configuration with mandatory PAR and PS256. Use the actual
module outcomes to decide whether a compatibility change is needed.

## Advertised App prompt values

Verify all three values advertised by Visa App using a registered test client and PAR. The deployed
end-to-end behavior is pending measurement.

- `none`: An eligible Visa session returns a code without interaction. With no usable session,
  expect `login_required` at the registered callback without a sign-in screen.
- `login`: An existing Visa session still leads to an interactive sign-in.
- `create`: The request starts the App account creation flow.

Record the tested release, browser outcome and callback result for each case. Track these as App
behavior checks and use the official Basic OP plan to establish which cases are required for
certification.

## Done when

- The agreed Basic OP certification target is documented and all required modules finish
  successfully.
- The final log ZIP and any requested browser evidence are recorded with suite and release versions.
- The Basic OP submission is accepted and its certification listing is recorded.

[OIDF OIDC OP testing](https://openid.net/certification/connect_op_testing/) ·
[OIDC Core 1.0](https://openid.net/specs/openid-connect-core-1_0.html)
