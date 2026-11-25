# Decide Org authentication and step-up requirements by operation (WA-008)

Owners: Org product and security owners. Status: policy decision deferred.

At the [audit baseline](2026-11-18-webauthn-verifier-contracts.md), Org ceremony endpoints
were unavailable. The assurance document described passkey-only normal step-up. The emergency
access document described Entra followed by a passkey for normal access and a passkey for
standby access, with step-up unavailable in standby. The Entra ADR also mentioned a Secret
stage. These sources need an owner decision before using them to admit a concrete workflow.
[Assurance policy](../security/authentication-assurance-levels.md),
[emergency access](../security/org-emergency-access.md) and [Entra ADR](../../adr/org-entra-id-sign-in-boundary.md).

## Decision requested when selected

Record an owner-approved matrix for normal login, ordinary reauthentication, adding and removing
a credential, high-risk operations, and emergency or recovery access. For each operation state
the permitted existing methods or combinations, acceptable external issuer evidence, freshness,
phishing resistance, achieved assurance, and authority to finalize the session or operation.

The owner wants Org to support a choice of authentication methods while preserving applicable
MFA and step-up requirements. Introducing or restoring a provider, password, OTP or recovery
path needs a separate decision. For a WebAuthn path retain required UV and UP and registration
attestation `none`. Device or manufacturer provenance cannot be inferred from this registration.

## Acceptance

Reconcile the owning policy documents after that decision. For each subsequently approved path,
exercise allowed and refused method combinations, stale evidence, partial sign-in, and the
requested operation in normal and standby sessions. Verify the resulting assurance and session
effect in both success and refusal cases. Keep the separate
[hardware compatibility experiments](2026-11-11-passkey-authenticator-compatibility-experiments.md)
available for device evidence.
