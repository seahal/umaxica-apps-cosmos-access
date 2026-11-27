# DPoP Proof Request Binding Follows RFC 9449 (2026-11-27)

## Status

Accepted (2026-11-27, owner, in conversation): relax the three checks below, with tests and this
record of the reasons.

## Context

`DpopProofVerifier` (`app/lib/dpop_proof_verifier.rb`) checks every DPoP proof that Visa accepts at
PAR, the token endpoint and protected resources such as userinfo. The OpenID Foundation FAPI 2.0
module `fapi2-security-profile-final-dpop-negative-tests` (run SPksibn659lsi5g,
`evidence/2026-11-27-oidf-fapi2-happy-flow-P7K3.md`) sent three valid proofs to userinfo that Visa
answered with `401 invalid_token`:

1. `htu` carried a query and a fragment. RFC 9449 section 4.3, check 9, requires the `htu` claim to
   match the request URI "ignoring any query and fragment parts". Visa refused any query or fragment.
2. The proof used a 15-byte `jti`. RFC 9449 section 4.2 requires a unique identifier with
   negligible collision probability and gives 96 bits of randomness only as an example; it sets no
   minimum length. Visa refused a `jti` shorter than 16 bytes.
3. `htu` used upper-case scheme and host letters. RFC 3986 sections 6.2.2.1 and 6.2.3 make scheme
   and host case-insensitive. Visa compared them case-sensitively.

Each refusal was stricter than the standard. A conforming client following the RFC could be refused
for a correct proof, which works against the standards-only OP direction
(`adr/standards-only-op-and-library-based-rps.md`).

## Decision

- `htu` is compared with the request URI after dropping query and fragment. An `htu` that carries
  userinfo (`user@host`) is still refused, because credentials are never part of an HTTP request URI
  and their presence indicates a malformed or hostile proof.
- Scheme and host are lowercased before comparison. The path stays case-sensitive, and the default
  port is still omitted, as before.
- The `jti` length bound is 1 to 256 bytes, matching the client-assertion `jti` bound in
  `OidcClientAssertionJwt`. An empty `jti` is still refused.

## Why this keeps the security property

DPoP binds a proof to one method and one resource; the query and fragment are not part of that
binding in RFC 9449, and the host case does not change which server is addressed. Replay protection
does not depend on `jti` length: where Visa records `jti` values (`record_jti: true`), a repeated
`jti` for the same key is refused as `jti_replay` regardless of its length, and `iat` still limits
each proof to a 90-second window. A short `jti` can only collide with that client's own earlier
proofs, which the client controls.

## Consequences

- Tests in `test/lib/dpop_proof_verifier_test.rb` cover: query, fragment, and both on `htu`
  (accepted); userinfo on `htu` and a path that differs once the query is removed (refused); upper-case
  scheme and host (accepted); a path that differs only in case (refused); `jti` of 1, 15 and 256
  bytes (accepted), 257 bytes and empty (refused); and a short `jti` refused on replay.
- The normalized `htu` stored with recorded `jti` values is now lower-case and query-free; this
  changes no stored contract, because the replay key is `jti` with `jkt`.
