# Dedicated Database for Non-OP Auth Ceremony Persistence

Status (2026-11-25): backlog / unaccepted proposal. Independent of whether `auth` and `visa` are
split into separate applications or deployments.

## Purpose

Add a dedicated database (or per-realm auth databases) for persistence that completes entirely
within `auth` and is not part of OpenID Provider (`visa` / OP) protocol responsibility, moving
those tables out of `op_base_app` and `op_base_org`.

## Background

`op_base_app` and `op_base_org` currently store both:

1. **OP (`visa`) protocol state**: OIDC grants, tokens, DPoP proof state, PAR, logout hints,
   Governance revocation receipts, and cross-surface handoff/admission bindings.
2. **Auth-only ceremony state (non-OP)**: credential gateway flows and transient ceremony records
   that belong solely to `auth`.

Separating auth-only persistence into its own database clarifies data ownership even if `auth` and
`visa` remain in one repository, reduces blast radius and schema coupling on `op_base_*`, and
serves as a prerequisite step if `auth` and `visa` are later split completely.

## Candidate Tables to Move Out of `op_base_app` / `op_base_org`

Auth-only ceremony, flow, candidate, and replay tables (confirm exact list and foreign keys before
implementation):

- **Ceremony sessions**: `ClientAuthCeremonySession` / `OperatorAuthCeremonySession` (and status
  reference tables) — note that `BaseFapiVisaConfirmation#validate_attached_parent!` currently reads
  this table from Visa and must be decoupled if moved.
- **Sign-in / Sign-up flows**: `ClientSignInFlow` / `OperatorSignInFlow`, `ClientSignUpFlow` /
  `OperatorSignUpFlow` (and state/status reference tables).
- **Credential ceremony transactions**:
  - `ClientPasskeyCeremonyTransaction` / `OperatorPasskeyCeremonyTransaction`
  - `ClientEmailCeremonyTransaction` / `OperatorEmailCeremonyTransaction`
  - `ClientTelephoneCeremonyTransaction` / `OperatorTelephoneCeremonyTransaction`
  - `ClientTotpCeremonyTransaction`
  - `ClientSecretCredentialCeremonyTransaction` / `OperatorSecretCredentialCeremonyTransaction`
  - `ClientSocialCeremonyTransaction`, `ClientOauthCallbackState` / `OperatorOauthCallbackState`
- **Ceremony candidates**: `IdentityPasskeyCeremonyCandidate`, `OperatorPasskeyCeremonyCandidate`,
  `IdentitySecretCredentialCeremonyCandidate`, `IdentityTotpCeremonyCandidate`,
  `IdentitySocialCeremonyCandidate`.
- **Replay protection and auth receipts**: `TurnstileReplay`, `SecurityConsumedJti`,
  `SecurityOneTimeReveal`, `ClientSecretSignInReceipt`, `ClientEmergencySignInOperation`.

## Decide Before Starting

- **Database topology**: whether to add one shared `auth` database or realm-separated databases
  (`auth_app` / `auth_org`) consistent with `op_base_app` / `op_base_org`.
- **Rename `op_base_app` / `op_base_org` to `op_visa_app` / `op_visa_org`**: along with moving
  non-OP auth tables out, rename `op_base_app` / `op_base_org` (connections, database names,
  migration directories, schema dumps, and `OpBaseAppRecord` / `OpBaseOrgRecord`) to
  `op_visa_app` / `op_visa_org` so the OP database naming reflects Visa ownership.
- **Foreign keys to OP/handoff tables**: audit any foreign keys from auth-only tables to
  `ClientAuthAdmissionBinding` / `ClientOidcAuthorizationTransaction` /
  `ClientStepUpCeremonyTransaction` and replace them with logical references before moving tables.
- **Active Record Encryption keys**: decide whether the new auth database uses its own
  `ActiveRecord::Encryption` key set (recommended if preparing for full key isolation).
- **Migration and rollback strategy**: define the cutover plan for development, test, and deployed
  environments (`config/database.yml`, Compose/Postgres setup, and `db/*_migrate`).

## Related Backlog

- `plans/backlog/2026-11-25-auth-visa-full-separation.md`
