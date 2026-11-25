# Visa OP ID and Logout Token PS256/RS256 Support

Status: verified locally (2026-11-24). Acceptance authority: the owner's explicit
request in the attached implementation brief and the accepted amendment in
[`cosmos-jwt-ps256-and-op-signing-in-aws-kms.md`](../../adr/cosmos-jwt-ps256-and-op-signing-in-aws-kms.md).

## Purpose

Allow Visa App and Org to issue OIDC ID Tokens and Back-Channel Logout Tokens using the algorithm
selected by each registered client, while preserving PS256-only signing for FAPI clients and every
other JWT family.

## Scope

- Add optional, independent RS256 signing-key records for the Visa App and Org issuers.
- Bind ID Token and Logout Token signing and verification to the registered client algorithm and
  the matching realm key record.
- Publish algorithm metadata and public keys only when the corresponding Visa RS256 key is active
  and valid.
- Preserve key-size, reserved-`kid`, global-`kid`, state, rotation and revocation controls.
- Keep local verification separate from deployment and official certification.

## Exclusions

- RS256 for Auth surfaces, RP client keys, access tokens, DPoP proofs, client assertions, ceremony
  tokens or Jump tokens.
- Database migrations, deployment, production secret changes, or claims of OpenID/FAPI
  certification.

## Acceptance

- AC-1: Visa App and Org issue and verify ID Tokens and Logout Tokens with either PS256 or RS256
  according to the exact registered client policy. Verification pins the expected algorithm, token
  header, realm and algorithm-specific issuer key; unsupported algorithms and cross-realm keys fail.
- AC-2: The nine first-party RP clients explicitly request PS256. An external client without an
  `id_token_signed_response_alg` setting defaults to RS256; any other configured value fails.
- AC-3: PS256 and RS256 use distinct RSA public-key material. Each RSA key is at least 3072 bits;
  global `kid` uniqueness and the one-active-key-per-RS256-record invariant hold. Partial optional
  RS256 configuration fails; empty configuration preserves PS256-only operation.
- AC-4: Discovery advertises RS256 only when that Visa realm has a valid active RS256 key. The same
  realm JWKS publishes its PS256 surface keys and configured RS256 verification keys. Auth and RP
  key sets remain PS256-only.
- AC-5: Rotation keeps grace keys usable for existing tokens until revocation; revoked keys are
  removed from JWKS and rejected by ID Token verification. Missing or invalid RS256 signing keys
  fail closed without PS256 fallback.
- AC-6: No schema or migration changes are required. No production keys, secrets or deployments are
  modified, and no official conformance result is claimed.

## Verification mapping

- AC-1, AC-2: `test/values/oidc_client_id_token_algorithms_test.rb`,
  `test/services/oidc_issuer_test.rb`, `test/services/oidc/end_session_request_test.rb`, and
  `test/integration/acceptance_wu02_issuer_consistency_test.rb`.
- AC-3, AC-5: `test/unit/jit/security/jwt/visa_op_rs256_signing_test.rb` and
  `test/values/oidc_client_id_token_algorithms_test.rb`.
- AC-4: `test/unit/jit/security/jwt/visa_op_rs256_signing_test.rb`,
  `test/services/oidc/discovery_document_test.rb`, and
  `test/unit/jit/security/jwt/jwk_test.rb` / `jwks_test.rb`.
- AC-6: reviewed diff and `git diff --check`; no migration or production configuration change.

## Verification evidence

Verified in the local worktree based on HEAD `a78de49b6` (the scoped changes are uncommitted):

- The scoped Rails regression suite passed: 158 runs, 1,033 assertions, no failures, errors or
  skips. It covered JWK/JWKS parsing, RS256 registry and rotation, App/Org ID and Logout Tokens,
  client policy, issuer selection, Discovery, end-session hints, token exchange and existing
  refresh/session behavior.
- `bin/rubocop` on the 33 scoped Ruby files reported no offenses; `ruby -c` passed for all 33.
- `git diff --check` passed for the scoped tracked changes. New scoped files have no trailing
  whitespace.
- TDD confirmed Red then Green for expected-algorithm pinning, cross-algorithm key-material reuse,
  and rejection of unknown issuer records.
- No migration, production key, secret or deployment was changed. Live endpoint behavior and
  official OpenID Foundation certification remain unverified and are outside this implementation
  acceptance.
