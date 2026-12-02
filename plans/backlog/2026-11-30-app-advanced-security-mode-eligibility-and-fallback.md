# APP `ADVANCED` Security Mode Eligibility and Post-Enablement Fallback Policy

Recorded 2026-11-30. Status: backlog (concept / pre-implementation). Deferred so APP `NORMAL`
identifier-first passkey sign-in and contact/removal invariants are completed first.

## Canonical Security Mode Names

Both Access and Cockpit define only two Security Modes across models and policies
(`SecurityModeConfigurable`, `ClientSecurityMode`, `OperatorSecurityMode`):

- `NORMAL = 3` (default for APP/COM sign-up)
- `ADVANCED = 7` (high-assurance mode; `STRICT` was retired by
  `adr/authentication-security-mode.md` A2 and
  `adr/authentication-security-cycle-consolidation-2026-10-15.md` §2.1)

This backlog item uses `ADVANCED` as the canonical domain and constant name. Any future
user-facing label (such as "Strict") must remain a locale/UI choice unless an ADR explicitly
supersedes A2 and §2.1.

## Proposed Eligibility Policy for APP `ADVANCED`

To enable `ADVANCED` (`security_mode_id = 7`) on an APP Identity (`Client`), require all three on
the same Identity under the `Client` writer lock:

1. At least one verified, effective email address.
2. At least one verified, effective phone number.
3. At least two distinct, active passkeys owned by that Identity.

These are enablement and holding minimums. Each individual sign-in still uses one verified,
effective contact identifier (email or phone) and one active passkey owned by that Identity.

## Post-Enablement Fallback Policy (When an `ADVANCED` Identity Falls Below Minimum)

### 1. User-initiated removal

Refuse removal under the `Client` writer lock if the post-removal state would leave:

- fewer than 1 verified, effective email address, or
- fewer than 1 verified, effective phone number, or
- fewer than 2 active passkeys.

To remove a credential below the floor, the owner must first replace it (keep counts at or above
the minimum) or explicitly downgrade `ADVANCED` -> `NORMAL` via passkey step-up with full session
revocation (`adr/authentication-security-cycle-consolidation-2026-10-15.md` §2.5).

### 2. Involuntary loss or revocation

Do not automatically downgrade `ADVANCED` -> `NORMAL` (preserves owner-held Security Mode B3).
Apply a fail-closed remediation gate modeled on the ORG D-92/D-132 precedent
(`OrgSecondPasskeyGate`):

- **Still sign-in capable** (`>= 1` active passkey and `>= 1` verified, effective email or phone):
  allow identifier-first passkey sign-in, but restrict the session to remediation only (adding the
  missing passkey/email/phone, explicit owner downgrade to `NORMAL` via passkey step-up, or
  sign-out). Block ordinary RP access until all three minimums are restored.
- **Not sign-in capable** (`0` active passkeys, or `0` verified, effective email and `0` verified,
  effective phone): refuse ordinary sign-in (no social, email OTP, or Secret bypass). Recovery
  depends on the Pending WU-2/WU-5 recovery policy and must be decided before rollout.

### 3. Existing `ADVANCED` Identities already below minimum

Do not silently downgrade or waive the requirements. Audit existing APP `Client` rows with
`security_mode_id = 7` before activation (D-92 migrated existing APP rows to `NORMAL = 3`, and the
APP mode-transition writer is not yet enabled). Any noncompliant `ADVANCED` Identity enters the
same remediation-only gate above (or the Pending recovery workflow if sign-in is impossible).

## Prerequisites Before Reopening for Implementation

1. Complete and verify APP `NORMAL` identifier-first passkey sign-in, contact addition/removal, and
   `AuthenticationCredentialInventory` invariants first.
2. Ensure Base APP supports adding and verifying both email addresses and telephone numbers for
   signed-in accounts (currently `Base::App::Identity::TelephonesController` renders
   `add_unavailable`, and `Base::App::Identity::EmailsController` allows addition only during
   first-method bootstrap).
3. Close the sign-in mode gate in Cockpit `ClientAuthenticationProofCommitter`
   (`authenticate_social!`, `authenticate_email!`, `authenticate_secret!`) so `ADVANCED` accounts
   cannot bypass passkey-only sign-in.
4. Accept and implement the Q-1 / O-10 Security Mode transition design
   (`specs/op-mediated-step-up/contracts/q1-security-mode-implementation-design.md`).
5. Reconcile `VERIFIED` vs. `VERIFIED_WITH_SIGN_UP` status handling across contact lookup,
   eligibility checks, and removal guards.
6. Amend `adr/authentication-security-mode.md`,
   `adr/authentication-security-cycle-consolidation-2026-10-15.md`, and the `security_mode_id`
   state-machine inventory in `docs/mermaid/`.
