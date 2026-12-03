# Certify Visa App for FAPI 2.0 Security Profile Final

Status: development plan passed with one warning on 2026-11-28. Not submitted. The production rerun,
log ZIP, and OIDF review of the seven REVIEW modules remain.

## Reconciliation (2026-12-03)

Plan `5o1eJAUG8qbaV` (`plain_fapi`, OpenID Connect, `private_key_jwt`, DPoP) finished with 0 FAILED:
43 PASSED, 1 WARNING, 2 SKIPPED, 7 REVIEW. Evidence:
[2026-11-27](../../evidence/2026-11-27-oidf-fapi2-happy-flow-P7K3.md). The earlier interrupted run
is [2026-11-25](../../evidence/2026-11-25-oidf-conformance-run-K7Q2.md).

| Item                                                               | Class                          | Current fact                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      |
| ------------------------------------------------------------------ | ------------------------------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Suite clients, PAR, PKCE, DPoP, code redemption, refresh, UserInfo | Done on the development issuer | Includes the later fixes for the client 2 redirect URI, hidden-root session replacement, cancellation `form-action`, DPoP proof checks, the refresh nonce challenge, and DPoP key rotation on refresh.                                                                                                                                                                                                                                                                                                                            |
| `claims` parameter module and mTLS alias module                    | Done as permitted skips        | `claims_parameter_supported` is omitted on purpose. Visa uses DPoP, so `mtls_endpoint_aliases` is absent.                                                                                                                                                                                                                                                                                                                                                                                                                         |
| WARNING `EnsureIdTokenDoesNotContainNonRequestedClaims`            | Owner decision                 | The ID Token includes `authentication_epoch`, `typ` (`id-token+jwt`), and `act` (realm string). `typ` and `act` are required by `SecurityJwtOidcIdTokenCodec` decode, which RP-Initiated Logout uses for `id_token_hint`. `authentication_epoch` is added for App in `OidcIdTokenIssuer#payload`; this repository has no reader of that claim. External RPs were not checked. Do not remove the claims in this change.                                                                                                            |
| REVIEW #18, #19, #25, #44, #45, #46                                | Manual suite evidence          | These end on a Visa error page, which the suite accepts pending OIDF review. #18 and #19 send a different `nonce` or `state` outside the pushed request and are refused. #25 is authorization without PAR. #44–#46 are a reused, expired, or foreign `request_uri`.                                                                                                                                                                                                                                                               |
| REVIEW #22 `state-only-outside-request-object-not-used`            | Code fix, suite not rerun      | The 2026-11-27 run refused a `state` that existed only on the query. The suite prefers a successful authorization that does not use that value. The error page is allowed but can be questioned. As of 2026-12-03 the query value is ignored when the pushed request omitted `state`, and a disagreeing copy is still refused. Local coverage is in [evidence/2026-12-03-oidf-fapi2-backlog-reconciliation-M4Q8.md](../../evidence/2026-12-03-oidf-fapi2-backlog-reconciliation-M4Q8.md). The official module has not been rerun. |
| Token-endpoint 429 and the 60-second `request_uri`                 | Operational                    | One address sending the whole plan can hit 10 requests/minute. Waiting to sign in client 2 must happen after authorize, not between PAR and authorize.                                                                                                                                                                                                                                                                                                                                                                            |
| Log ZIP and submission                                             | Manual                         | Not exported. The tested key was `development-visa-app-ps256-a`.                                                                                                                                                                                                                                                                                                                                                                                                                                                                  |

## Goal

Obtain OIDF FAPI 2.0 Security Profile Final certification for the Visa App authorization server at
`https://visa.umaxica.app`. Select the authorization code variant with OpenID Connect,
`private_key_jwt` and DPoP. Prepare this work alongside the OIDC plans and run the final plan after
[Basic OP](2026-11-24-visa-app-oidc-basic-op.md) has been addressed.

## Work

- Prepare the suite's two confidential clients with distinct IDs and dedicated PS256 signing keys.
  Register the suite callbacks and public JWKs. Prepare a test user and a DPoP protected JSON GET
  endpoint. Confirm that the deployed edge permits the suite's requests and browser redirects.
- Capture metadata, TLS and signing key checks. Confirm authenticated PAR, S256 PKCE, issuer
  identification in the authorization response, code redemption, OIDC ID tokens and access to the
  protected resource.
- Run every required module for the selected variant. Record positive and negative outcomes across
  PAR, redirects, client assertions, code redemption, DPoP and applicable refresh behavior. Use the
  [historical gap review](../2026-11-20-fapi-oidc-conformance-gap-review.md) to guide triage, and
  verify each candidate gap against the current revision and actual suite results.
- Record the exact plan, variants, version, Access release, issuer and evidence references. Review
  warnings and gather the browser evidence requested by the suite.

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
