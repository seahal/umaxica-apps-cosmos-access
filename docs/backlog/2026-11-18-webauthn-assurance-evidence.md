# Separate registration evidence from achieved assurance (WA-004)

Owner: Access Auth and Visa. Status: deferred for owner review.

The [audit baseline](2026-11-18-webauthn-verifier-contracts.md) reproduced a successful
registration returning true from `aal2_aligned?`. Registration and assertion both constructed
the same context. The predicate used UV and UP alone, and `phishing_resistant?` always returned
true. The audit found no production authorization consumer elevating a session on this result.
[Authentication context](../../app/values/webauthn/authentication_context.rb) and
[existing verifier expectations](../../test/unit/webauthn/verifiers_test.rb).

## Decision and acceptance

Consider exposing verified ceremony facts from the verifier and assigning achieved assurance
at the owning authorization boundary. A separate registration and assertion result type is an
alternative if consumers need that distinction. Selection includes explicit approval to change
the existing expectation about the registration predicate. Inventory consumers first.

Verify that a successful registration can add a credential under the approved registration
workflow without establishing a login, MFA completion or fresh step-up. Verify that a valid
assertion carries method, UV, UP and verification time to the relevant policy. Check achieved
assurance, phishing resistance, operation scope and freshness independently. Preserve existing
credential records and session assurance values. [Assurance policy](../security/authentication-assurance-levels.md).
