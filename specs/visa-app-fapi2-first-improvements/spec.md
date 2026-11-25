# Visa App FAPI 2.0 first implementation slice

Status: closed

Date: 2026-11-24

This change closes six code-level gaps in Visa's FAPI 2.0 Security Profile Final implementation.
It records a local implementation slice only. It does not claim that the OpenID Foundation
conformance suite passed, that Visa is certified, or that a deployment was performed.

## Authority and scope

The owner authorized the six acceptance criteria below. They implement the selected findings in:

- `plans/backlog/2026-11-24-visa-app-fapi-2-dpop-and-par-conformance-gaps.md`
- `plans/backlog/2026-11-24-visa-app-fapi-2-token-exchange-and-refresh-gaps.md`
- `plans/backlog/2026-11-24-visa-app-oidc-security-boundary-followups.md`

The accepted refresh behavior follows the 2026-11-20 owner decision in
`adr/standards-only-op-and-library-based-rps.md` and RFC 9449 §5.

## Acceptance criteria

- AC-1: DPoP accepts PS256 proofs with RSA public keys of at least 2048 bits. Public JWKs may
  include `use: "sig"` and `alg: "PS256"`; other values, private-key parameters, and unknown
  attributes remain rejected.
- AC-2: The token endpoint rejects a client from the wrong App/Org realm before verifying its
  client assertion or consuming the assertion `jti`.
- AC-3: With `private_key_jwt`, an omitted form `client_id` uses the unverified assertion `sub`
  only to find a candidate client, then verifies the assertion with that client's registered key.
  A supplied form `client_id` must match the verified `iss` and `sub`.
- AC-4: Code redemption uses the client's PAR eligibility in the expected realm, requires
  `openid`, and accepts only scopes within `client.allowed_scopes`. Missing, invalid, and
  mismatched DPoP proofs use `invalid_dpop_proof`; nonce challenges remain `use_dpop_nonce`.
- AC-5: A confidential-client refresh requires a valid DPoP proof but does not pin the request to
  the previous `usage.dpop_jkt`. The new Access Token's `cnf.jkt` is the current proof's key.
  An invalid nonce returns `use_dpop_nonce` and a fresh `DPoP-Nonce` header.
- AC-6: Grant revocation and replay handling commit when a client has no registered
  `backchannel_logout_uri`. Participant creation is skipped for that client; existing registered
  first-party participants retain their endpoint behavior.

## Exclusions

PAR optional `dpop_jkt`, `state`, and `nonce`; PAR `claims`; test-client registration;
rate-limits; Discovery algorithm changes; schema migrations; official conformance-suite execution;
deployment; and full FAPI/OIDC certification are outside this implementation slice.

## Acceptance-to-test mapping

| Criterion | Regression coverage |
| --- | --- |
| AC-1 | `test/lib/dpop_proof_verifier_test.rb`: “PS256 DPoP accepts a 2048-bit RSA key and the optional sig and PS256 JWK attributes”; “PS256 DPoP rejects RSA public JWKs below the 2048-bit minimum”; “DPoP rejects public RSA JWK use and alg values outside sig and PS256”; “DPoP rejects unknown public RSA JWK attributes”. |
| AC-2 | `test/services/oidc_token_exchange_boundary_test.rb`: “cross-realm client assertions are rejected without consuming their JTI”. |
| AC-3 | `test/services/visa/app/oidc_authorization_result_finalizer_test.rb`: “App resolution code exchanges at the token endpoint with client authentication and DPoP” covers omitted `client_id`, mismatch rejection, and successful exchange. |
| AC-4 | `test/services/visa/app/oidc_authorization_result_finalizer_test.rb`: “a registered App client redeems openid and profile with valid DPoP”; `test/services/oidc/token_exchange_service_test.rb`: “a PAR-enabled client reaches authorization-code redemption”. |
| AC-5 | `test/services/oidc/token_exchange_service_test.rb`: “refresh grant binds the current DPoP proof when the grant has no stored DPoP binding”; “refresh grant binds a different valid DPoP proof key to the new access token”. The token-endpoint nonce and rotation path is also covered by “App resolution code exchanges at the token endpoint with client authentication and DPoP”. |
| AC-6 | `test/operations/op_authority_stop_committer_test.rb`: “an App grant without a back-channel URI does not prevent the root and grants from stopping”; “an Org grant without a back-channel URI does not prevent the root and grants from stopping”; “stop_grant revokes a client grant without a back-channel URI”. Authorization-code replay and subsequent UserInfo refusal are covered in `test/services/visa/app/oidc_authorization_result_finalizer_test.rb` under “Base passkey code exchange requires a DPoP nonce and preserves authentication evidence”. |

Verification observations are recorded in
`evidence/2026-11-24-local-regression-and-static-checks.md`.
