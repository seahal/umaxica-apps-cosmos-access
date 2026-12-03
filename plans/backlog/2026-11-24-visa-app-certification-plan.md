# Visa App certification plan

Status: development suite results reconciled on 2026-12-03. Config OP and FAPI 2.0 Security Profile
Final have passing development runs. Submission, a production-key rerun, and the Basic OP target
decision remain. Do not archive this plan until those are done.

## Reconciliation (2026-12-03)

Compared with
[evidence/2026-11-25-oidf-conformance-run-K7Q2.md](../../evidence/2026-11-25-oidf-conformance-run-K7Q2.md)
and
[evidence/2026-11-27-oidf-fapi2-happy-flow-P7K3.md](../../evidence/2026-11-27-oidf-fapi2-happy-flow-P7K3.md).

| Work                                                    | Class                                         | Current fact                                                                                                                                                  |
| ------------------------------------------------------- | --------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Config OP official plan                                 | Done on the development issuer                | Passed (36 success). Log ZIP, production signing key, and submission remain.                                                                                  |
| FAPI 2.0 Security Profile Final, plan `5o1eJAUG8qbaV`   | Done on the development issuer, not submitted | 43 PASSED, 1 WARNING, 2 SKIPPED, 7 REVIEW, 0 FAILED.                                                                                                          |
| Basic OP and the OIDC logout plans                      | Owner decision                                | The plans require `client_secret_basic` and a non-PAR authorization request. Visa stays on PAR, DPoP, and `private_key_jwt`.                                  |
| ID Token warning (`authentication_epoch`, `typ`, `act`) | Owner decision                                | Removing the claims changes the ID Token contract. Not changed.                                                                                               |
| Query `state` that the pushed request omitted           | Code fix, suite not rerun                     | Implemented 2026-12-03 ([local evidence](../../evidence/2026-12-03-oidf-fapi2-backlog-reconciliation-M4Q8.md)). The 2026-11-27 run left module #22 in REVIEW. |
| Production release, log ZIP, submission                 | Manual                                        | The recorded runs used the development key `development-visa-app-ps256-a` through the Cloudflare Tunnel.                                                      |

## Sequence

1. [OIDC Config OP](2026-11-24-visa-app-oidc-config-op.md). Capture the public App issuer baseline,
   launch the official plan and fix metadata or connectivity failures.
2. [OIDC Basic OP](2026-11-24-visa-app-oidc-basic-op.md). Confirm compatibility early. If the
   official plan and the App FAPI policy require different behavior, resolve the certification
   target decision before implementation and record what each target represents.
3. [FAPI 2.0 Security Profile Final](2026-11-24-visa-app-fapi-2-security-profile-final.md). Prepare
   the suite registrations, keys, callbacks and protected resource in parallel. Run the selected
   plan, fix confirmed gaps and preserve the successful results.

Use this as the working order for testing. Submission processing may run independently once a
profile has a complete evidence package. The Umaxica checker can help diagnose connectivity; treat
checker passes as public-configuration checks, not official conformance results.

## Review findings and linked work (2026-11-24)

A read-only review against the current working tree (`a78de49b6` plus uncommitted changes), live
public endpoints (`https://visa.umaxica.app`), and the official OpenID Foundation conformance suite
definitions identified four decomposed workstreams:

- [FAPI 2.0 conformance test environment](2026-11-24-visa-app-fapi-2-conformance-test-environment.md)
  (suite session, two confidential clients with public PS256 keys and callbacks, test user, egress
  IP / rate-limit readiness, deployed revision and live JWKS `kid` verification).
- [FAPI 2.0 DPoP and PAR conformance gaps](2026-11-24-visa-app-fapi-2-dpop-and-par-conformance-gaps.md)
  (2048-bit RSA and `use`/`alg` in DPoP JWK validation; optional `dpop_jkt`, `state`, `nonce`, and
  `claims` handling at PAR).
- [FAPI 2.0 token exchange and refresh gaps](2026-11-24-visa-app-fapi-2-token-exchange-and-refresh-gaps.md)
  (optional form `client_id` with `private_key_jwt`, removing hardcoded `base-app-ww` and
  `["openid"]`-only checks in code redemption, `invalid_dpop_proof` alignment, and removing the
  remaining `dpop_jkt` pin on confidential-client refresh).
- [OIDC security boundary follow-ups](2026-11-24-visa-app-oidc-security-boundary-followups.md)
  (App/Org realm check ordering before `jti` consumption at `/oauth/token`, safe grant revocation on
  code replay for clients without back-channel logout URIs, and UserInfo `Bearer` error status).

Confirmed in the 2026-11-24 review:

- Historical 2026-11-20 findings A1, A2, A3 (refresh rotation), A4, A7, and A8 are resolved in the
  current working tree; confirm the deployed release includes them before running the suite.
- Visa returns directly to the registered RP callback (`303 See Other`, preserving existing query
  parameters such as `?dummy1=lorem&dummy2=ipsum`); Jump is not involved in the return path.

## Submission and follow-up

- Track each profile separately through preparation, official execution, evidence export, submission
  and listing. Keep observed test results tied to the tested Access release.
- Export each profile's log ZIP and prepare the release information, signed declaration and payment
  details. Use dedicated test credentials and retire any exposed test credentials before results are
  published. Submit according to OIDF's instructions after owner authorization.
- Review the App results before planning Org. Org has a separate issuer and requires its own scope
  decision and test evidence.

[Official Conformance Suite](https://www.certification.openid.net/) ·
[OIDF submission instructions](https://openid.net/certification/how-to-submit-your-certification-request/)
