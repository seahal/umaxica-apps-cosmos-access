# Certify Visa App for FAPI 2.0 Security Profile Final

Status: planned. The module list and acceptance results come from the selected official plan.

## Goal

Obtain OIDF FAPI 2.0 Security Profile Final certification for the Visa App authorization server
at `https://visa.umaxica.app`. Select the authorization code variant with OpenID Connect,
`private_key_jwt` and DPoP. Prepare this work alongside the OIDC plans and run the final plan
after [Basic OP](2026-11-24-visa-app-oidc-basic-op.md) has been addressed.

## Work

- Prepare the suite's two confidential clients with distinct IDs and dedicated PS256 signing keys.
  Register the suite callbacks and public JWKs. Prepare a test user and a DPoP protected JSON GET
  endpoint. Confirm that the deployed edge permits the suite's requests and browser redirects.
- Capture metadata, TLS and signing key checks. Confirm authenticated PAR, S256 PKCE, issuer
  identification in the authorization response, code redemption, OIDC ID tokens and access to the
  protected resource.
- Run every required module for the selected variant. Record positive and negative outcomes
  across PAR, redirects, client assertions, code redemption, DPoP and applicable refresh behavior.
  Use the [historical gap review](../2026-11-20-fapi-oidc-conformance-gap-review.md) to guide
  triage, and verify each candidate gap against the current revision and actual suite results.
- Record the exact plan, variants, version, Access release, issuer and evidence references.
  Review warnings and gather the browser evidence requested by the suite.

## 2026-11-24 code and suite review status

- **Official plan**: `fapi2-security-profile-final-test-plan` (`plain_fapi`, `openid_connect`,
  `private_key_jwt`, `dpop`, unsigned request, plain response).
- **Resolved from 2026-11-20 review (in current working tree)**: A1 (custom client-assertion `typ`),
  A2 (`aud` array acceptance), A3 (refresh-token rotation), A4 (direct non-PAR authorization), A7
  (public clients), and A8 (mandatory DPoP). Confirm the deployed release contains these changes.
- **Confirmed compatible**: Visa redirects directly to the registered callback URI (`303 See Other`)
  preserving existing query parameters (`?dummy1=lorem&dummy2=ipsum`) without involving Jump.
  `/oauth/userinfo` can serve as `resource.resourceUrl` once DPoP JWK validation is fixed and
  authenticated GET 200 is measured.
- **Decomposed blockers to address before full suite execution**:
  1. [Conformance test environment](2026-11-24-visa-app-fapi-2-conformance-test-environment.md)
  2. [DPoP and PAR conformance gaps](2026-11-24-visa-app-fapi-2-dpop-and-par-conformance-gaps.md)
  3. [Token exchange and refresh gaps](2026-11-24-visa-app-fapi-2-token-exchange-and-refresh-gaps.md)
  4. [OIDC security boundary follow-ups](2026-11-24-visa-app-oidc-security-boundary-followups.md)

## Done when

- Every required module finishes successfully for the selected configuration.
- The final log ZIP and supporting evidence are ready for submission.
- The FAPI 2.0 Security Profile Final submission is accepted and its listing is recorded.

[OIDF FAPI OP testing](https://openid.net/certification/certification-fapi_op_testing/) ·
[FAPI 2.0 Security Profile Final](https://openid.net/specs/fapi-security-profile-2_0.html)
