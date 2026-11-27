# DPoP Nonce Challenge Before Client Assertion Consumption (2026-11-27)

## Status

Accepted (2026-11-27, owner, in conversation): answer the refresh-token DPoP nonce challenge before
the client assertion is consumed, with a test and this record of the reason.

## Context

At the token endpoint, `OidcTokenExchangeCoordinator#call` authenticated the client first. Client
authentication with `private_key_jwt` records the assertion `jti` as consumed
(`SecurityConsumedJti`, replay protection under RFC 7523 section 3). For the refresh-token grant the
DPoP proof, including its nonce, was checked only afterwards. When the proof carried a missing or
stale nonce, Visa answered `use_dpop_nonce`, but the assertion was already consumed.

RFC 9449 section 8 describes `use_dpop_nonce` as a request to retry with a server-provided nonce.
The OpenID Foundation FAPI 2.0 module `fapi2-security-profile-final-refresh-token` (run
FuPx8V5AroOrlPr, `evidence/2026-11-27-oidf-fapi2-happy-flow-P7K3.md`) retried with the same client
assertion and a new proof; Visa refused the retry as `invalid_client` because the assertion `jti`
had been consumed by the challenged request. A client following the RFC could not complete a
refresh after a nonce challenge without minting a new assertion, which the RFC does not require.

## Decision

For `grant_type=refresh_token`, the coordinator first reads the DPoP proof without recording its
`jti` and without spending its nonce (`DpopProofVerifier` with `record_jti: false,
consume_nonce: false`). Only when that read finds a proof whose nonce is missing from the store or
already spent does it answer `use_dpop_nonce` with a fresh nonce, before client authentication. The
client assertion is then not verified, so its `jti` stays unconsumed and the client may retry with
the same assertion.

Every other case follows the existing order unchanged: client authentication, refresh-token
binding, realm, session and scope checks, and then the full DPoP validation that records the proof
`jti` and spends the nonce. Requests without a proof, or with a proof that fails for another reason,
keep their existing error precedence.

## Why this keeps the security property

- The challenge discloses only a fresh nonce bound to the proof key, method and URI. A nonce grants
  nothing by itself and is useless without a proof signed by that key.
- The client assertion is still verified and its `jti` consumed before any token is issued; a
  replayed assertion is still refused on any request that reaches issuance.
- The early read writes nothing: the proof `jti` and nonce are recorded and spent only by the full
  validation after client authentication, so they remain single-use as before.
- The realm used for the proof equals the realm the refresh token must belong to; a token from
  another realm is still refused as `invalid_grant` afterwards.

## Consequences

- `test/lib/dpop_proof_verifier_test.rb` covers `consume_nonce: false` leaving a live nonce usable
  and still reporting an unknown nonce.
- `test/services/visa/app/oidc_authorization_result_finalizer_test.rb` ("App resolution code
  exchanges at the token endpoint...") now retries a refresh after a nonce challenge with the same
  client assertion, asserts the `jti` is not consumed by the challenge and is consumed by the
  successful retry.
- The authorization-code grant keeps its existing order; its nonce challenge path passed the FAPI
  2.0 happy flow and is not changed here.
