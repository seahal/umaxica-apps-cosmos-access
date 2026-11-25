# Future Separation of Auth and Visa (Independent Databases and Keys)

Status (2026-11-25): backlog / unaccepted future option. Not scheduled for immediate execution.

## Purpose

Record the possibility of splitting `auth` (credential gateway for App/Org authentication and
registration ceremonies) and `visa` (OpenID Provider / Authorization Server) into independent
deployments or repositories with completely separate databases and cryptographic keys, along with
the concrete blockers observed on 2026-11-25.

## Observed Blockers for Full DB and Key Separation

### 1. Shared `op_base_app` / `op_base_org` Tables and Cross-Surface Row Locks

`app/services/base_auth_admission_coordinator.rb` coordinates `auth` and `visa` through shared
tables and database transactions with `lock.find` in `op_base_app` and `op_base_org`:

- `ClientAuthAdmissionBinding` / `OperatorAuthAdmissionBinding` (issued by Visa, session-attached
  by Auth in `BaseFapiAuthAdmission`, confirmed by Visa in `BaseFapiVisaConfirmation`, redeemed by
  Auth)
- `ClientOidcAuthorizationTransaction` / `OperatorOidcAuthorizationTransaction`
- `ClientStepUpCeremonyTransaction` / `OperatorStepUpCeremonyTransaction` (and related step-up
  context, session, commit, and outbox tables)
- `ClientVisaSensitiveAdmission` / `OperatorVisaSensitiveAdmission` /
  `ClientVisaSocialLinkAdmission`
- `BaseFapiVisaConfirmation#validate_attached_parent!` directly queries Auth's
  `AuthCeremonySession` table (`find_by`) to verify session liveness.
- Database foreign keys in `db/op_base_app_migrate/` and `db/op_base_org_migrate/` link Auth and
  Visa tables directly.

To separate databases, this shared-DB state machine must be replaced with an explicit protocol
(such as signed tokens or internal APIs) and cross-table foreign keys must be replaced with logical
references.

### 2. Shared Cryptographic Keys and Single Credentials Bundle

- **Single credentials set and `SECRET_KEY_BASE`**: Per `adr/runtime-secret-isolation-deferred.md`,
  all roles share one `config/credentials/<env>.yml.enc` and one `SECRET_KEY_BASE`. Services such
  as `SignSecretLookupDigest` and ceremony candidate stores derive HMACs directly from
  `Rails.application.secret_key_base`. Splitting `SECRET_KEY_BASE` requires extracting any
  cross-surface verification into dedicated asymmetric keys (for example, published via
  `.well-known/jwks.json`) or dedicated shared secrets where strictly necessary.
- **Active Record Encryption**: `lib/jit_security_active_record_encryption_key_provider.rb` loads a
  single `ACTIVE_RECORD_ENCRYPTION_*` key set used across Auth ceremony candidates, Visa logout
  hints (`OpAppGrantLogoutHint` / `OpOrgGrantLogoutHint`), and shared chronicles. Separate
  databases require independent encryption key sets per database.
- **JWT signing key isolation**: `lib/jit_security_jwt_registry.rb` and
  `lib/jit_security_jwt_local_keyset_installer.rb` currently filter private keys only for
  `RuntimeRole::RP_ROLES`; `auth-*` and `op-base-*` private key isolation (so `auth` cannot access
  OP signing keys) is not yet enforced.

### 3. Shared Valkey State (`valkey-kvs`)

- `BaseAuthAdmissionCoordinator` uses `Valkey::AuthState::OpaqueAdmissionStore` to exchange opaque
  handoff/result codes between `visa` and `auth`, and `SignOutNotice` uses
  `Valkey::AuthState::SignOutNoticeStore` (`docs/architecture/valkey-auth-state-topology.md`).
- Full infrastructure separation requires replacing shared Valkey state with stateless signed
  payloads or an explicit cross-service API.

### 4. Direct Cross-Surface Route Helpers (`visa` -> `auth`)

- Visa controllers call Auth named URL helpers directly, assuming both route files are drawn in the
  same Rails application:
  - `app/controllers/visa/app/oauth/authorizations_controller.rb` (`auth_app_ceremony_bindings_url`)
  - `app/controllers/visa/org/oauth/authorizations_controller.rb` (`auth_org_ceremony_bindings_url`)
  - `app/controllers/visa/app/authority_controller.rb` (`auth_app_verification_url`,
    `new_auth_app_verification_setup_url`)
  - `app/controllers/visa/org/authority_controller.rb` (`auth_org_verification_url`,
    `new_auth_org_verification_setup_url`)
- Replace these with origin + path construction from explicit configuration (matching how
  `BaseFapiAuthAdmission` already builds Visa URLs with `URI.join`).

### 5. Shared Operational Databases and Mixed Background Jobs

- `chronicle` (audit), `queue` (Solid Queue), and `primary` (Flipper) are shared in
  `config/database.yml`, and `app/jobs/` mixes Auth ceremony jobs (OTP delivery, sign-up expiry,
  ceremony purges) with Visa/OP jobs (OIDC transaction/PAR/DPoP purges, OP outbox dispatch).

## Guardrails Until Separation Starts

- Avoid adding new shared DB tables or cross-surface row locks between `auth` and `visa`.
- Avoid adding new `SECRET_KEY_BASE`-derived HMACs that must verify across `auth` and `visa`.
- Avoid adding new cross-surface Rails route helper calls between `visa` and `auth`.

## Related Backlog

- `plans/backlog/2026-11-25-auth-ceremony-dedicated-database.md` (separating auth-only non-OP
  tables into a dedicated database even without splitting the application)
