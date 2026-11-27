# DPoP Key Rotation on Refresh Updates the Grant Binding (2026-11-27)

## Status

Accepted (2026-11-27, owner, in conversation): when a refresh presents a new DPoP key, the grant
follows that key, with tests and this record of the reason.

## Context

Visa issues refreshed access tokens bound (`cnf.jkt`) to the key of the DPoP proof presented at the
refresh request, and already accepts a key that differs from the one used at code redemption
(`test/services/oidc/token_exchange_service_test.rb`, "refresh grant binds a different valid DPoP
proof key to the new access token"). RFC 9449 section 5 allows this for confidential clients, whose
refresh tokens are not bound to a DPoP key.

UserInfo accepts an access token only when `RpSession#matches_access_token_claims?` finds its
`cnf.jkt` equal to the grant's `dpop_jkt`. The refresh path never updated `dpop_jkt`, so a token
Visa had just issued for the new key was refused by Visa's own UserInfo with `invalid_token`. A grant
with no stored binding had the same defect: the refreshed token carried a `cnf.jkt` that never
matched the empty binding.

The OpenID Foundation FAPI 2.0 module `fapi2-security-profile-final-refresh-token` (run
VkzQATgiMunHceY, `evidence/2026-11-27-oidf-fapi2-happy-flow-P7K3.md`) generated a new DPoP key for
the refresh and was refused at UserInfo with the refreshed token.

## Decision

`OidcRefreshTokenIssuer` sets the grant's `dpop_jkt` to the key of the validated refresh proof,
inside the existing grant lock and in the same transaction that issues the refreshed tokens. The
refresh token itself, its digest and its rotation are unchanged.

## Why this keeps the security property

- Only a refresh that passed client authentication (`private_key_jwt`), refresh-token verification
  and a valid DPoP proof can change the binding, and only to the key that signed that proof.
- After the change, access tokens bound to the previous key no longer match the grant and are
  refused at UserInfo. Rotating the key therefore retires the old key's tokens instead of leaving two
  keys valid at once.
- A refresh that fails any check writes nothing, because the update happens only on the issuing
  path under the lock.

## Consequences

- The two refresh binding tests in `test/services/oidc/token_exchange_service_test.rb` now assert
  that the grant's `dpop_jkt` equals the presented key, that the refreshed token's claims match the
  grant, and that claims bound to the previous key no longer match. Before this change the first of
  them asserted that the binding stayed empty, which encoded the defect.
