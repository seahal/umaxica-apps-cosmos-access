# Bind the registration handoff to verified credential material (WA-007)

Owners: Access and Governance. Status: inter-service contract decision deferred.

At the [audit baseline](2026-11-18-webauthn-verifier-contracts.md), the retained issuer checked
the grant and transaction bindings and signed a caller-supplied candidate. When the challenge ID
was omitted, it substituted the transaction ID. The consumer checked issuer, audience, actor,
session, operation, transaction, grant, expiry and consumption. These checks leave the origin of
the candidate key unresolved. The issuer had no identified public ceremony caller. Some consumer
tests stubbed token decoding. [Issuer](../../app/operations/identity_passkey_ceremony_result_issuer.rb)
and [consumer](../../app/consumers/identity_passkey_ceremony_result_consumer.rb).

## Joint decision

Decide whether the retained result format has a role in the
[Access and Governance handoff](../../adr/access-is-a-pure-openid-provider.md). If retained,
accept only material produced by the successful registration verifier and carry its actual
challenge reference. Governance owns credential persistence. Define when its acknowledgement
allows Access to finish, how retries identify the same operation, and how either side recovers
after partial failure. Decide message compatibility, pending transaction handling and deployment
order before implementing either side.

## Acceptance

Use real registration evidence and signed handoffs to verify matching candidates, mismatched
candidates, wrong actor/session/realm/purpose and expiry. Exercise duplicate delivery, a committed
credential followed by lost acknowledgement, and retry. Observe the credential, pending state,
audit and final authorization effect independently across both databases. A successful enrollment
does not establish a login. Recheck revocation and owner eligibility at the appropriate boundary
when sign-in is connected. [Existing credential-version follow-up](2026-10-26-credential-version-recheck-at-root-issuance.md).
