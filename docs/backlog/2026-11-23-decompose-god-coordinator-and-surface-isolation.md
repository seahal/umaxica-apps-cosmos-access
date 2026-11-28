# Decompose God Coordinator, Isolate Surfaces, and Re-enable Complexity Guards

Status: Open (recorded from read-only sustainability audit on 2026-11-23). Owner: Access. Baseline:
`72009faeee9c67eb0c73d704cbfe77223377d6f9` plus working tree. Related:
[`2026-11-22-security-audit-cross-surface-controller-inheritance.md`](2026-11-22-security-audit-cross-surface-controller-inheritance.md),
[`2026-11-23-prune-monolith-remnants-and-unused-gems.md`](2026-11-23-prune-monolith-remnants-and-unused-gems.md).

## Scope

Addresses structural complexity and cross-surface coupling that amplify regression risk during
security edits: god classes/concerns, cross-surface `Auth::Org < Auth::App` inheritance, App/Org
twin drift, scattered security headers, and disabled RuboCop size limits.

## Findings

### 1. [High] `BaseAuthAdmissionCoordinator` God Singleton (1,674 LOC, 107 Methods) & Oversized Security Hotspots

- **Locations**:
  - `app/services/base_auth_admission_coordinator.rb` (1,674 LOC, 107 `class << self` methods — 3×
    larger than the next-largest file in the repo)
  - Other >400 LOC security hotspots: `app/models/concerns/step_up_ceremony_transactionable.rb`
    (563L / 39 methods), `app/controllers/concerns/sign_oidc_logout.rb` (531L / 40 methods),
    `app/services/oidc_authorization_code_redemption_service.rb` (504L / 40 methods),
    `app/services/valkey/auth_state/opaque_admission_store.rb` (502L),
    `app/operations/visa_app_oidc_authorization_result_finalizer.rb` (461L / 45 methods),
    `lib/jit_security_jwt_registry.rb` (447L / 38 methods),
    `app/models/concerns/oidc_authorization_transactionable.rb` (443L / 29 methods),
    `app/models/concerns/refresh_tokenable.rb` (427L / 34 methods),
    `app/services/oidc_token_exchange_coordinator.rb` (412L / 29 methods)
- **Risk**: Admission issuance, switch admissions, browser binding proofs, cancellation
  prepare/commit/encryption, step-up locking, curfew enforcement, and result redemption for both App
  and Org are fused into one flat singleton namespace, making lock order and side effects difficult
  to audit safely.
- **Required direction**: Split `BaseAuthAdmissionCoordinator` by bounded responsibility (e.g.,
  admission issuance/redemption, browser binding, cancellation, switch, step-up ticket coordination)
  and trim mixin stacking on authority controllers (currently 13+ concerns in the ancestor chain on
  `Visa::*::Oauth::AuthorizationsController`).

### 2. [High] Cross-Surface Controller/Service Coupling (`Auth::Org < Auth::App` & `VisaAppOidcAuthorizationResultFinalizer` Handling Org)

- **Locations**:
  - `app/controllers/auth/org/sign/in/passkeys_controller.rb:7`
    (`< Auth::App::Sign::In::PasskeysController`)
  - `app/controllers/auth/org/sign/in/passkey/options_controller.rb:8`
    (`< Auth::App::Sign::In::Passkey::OptionsController`)
  - `app/controllers/auth/org/sign/in/passkey/verifications_controller.rb:8`
    (`< Auth::App::Sign::In::Passkey::VerificationsController`)
  - `app/controllers/auth/org/sign/oidc_handoffs_controller.rb:7`
    (`< ::Auth::App::Sign::OidcHandoffsController`)
  - `app/operations/visa_app_oidc_authorization_result_finalizer.rb:100` (`def org?` branching 12+
    times inside `Visa::App::` namespace, invoked by
    `app/controllers/concerns/base_fapi_authorization_result.rb:33` for both App and Org)
- **Risk**: Violates `AGENTS.md` surface isolation. Already causes `Auth::Org` passkey sign-in to
  share `auth_app_default_web` rate-limit scope, render `auth/app/sign/in/passkeys/new`, and emit
  `sign.app.*` i18n keys.
- **Required direction**: Extract realm-neutral shared concerns/services with explicit realm
  configuration, break all `Auth::Org < Auth::App` inheritance, and move shared Visa finalization
  out of the `Visa::App::` namespace into explicit realm-aware abstractions.

### 3. [High] App/Org Twin Controller Drift & Scattered Security Header Mutations

- **Locations**:
  - 33 Visa App/Org twin controller pairs (2,539 LOC: 13 identical, 20 diverged), e.g.,
    `visa/{app,org}/oauth/authorizations_controller.rb` (different auth-host resolution and
    `?ticket=` vs `bootstrap` handling), `visa/{app,org}/api/v0/sensitive_admission*_controller.rb`
    (line-for-line duplicated DPoP/grant verification), `visa/org/authority_controller.rb:62`
    (`user_token_id` copy-paste remnant in `browser_risk_payload`)
  - 46 additional App/Org model/concern twin pairs (2,469 LOC)
  - Diverged dead copy: `app/controllers/concerns/base_fapi_authorization_response.rb:73`
    (`set_root_cookies!` omits DBSC registration header vs live
    `base_fapi_authorization_result.rb:138`)
  - Scattered security headers: `content_security_policy` mutated in 53 places across 22 files,
    `Cache-Control` in 42 places across 40 files, `Referrer-Policy` in 43 places across 39 files
- **Required direction**: Delete dead diverged duplicates, consolidate identical App/Org protocol
  logic into explicit realm-parameterized concerns, fix copy-paste drift (`user_token_id` in Org,
  auth-host resolution parity), and centralize per-surface CSP/`Cache-Control`/`Referrer-Policy`
  policies.

### 4. [Medium] Re-enable RuboCop Size & Complexity Guards

- **Location**: `.rubocop.yml` (1,924 lines, 447 cop stanzas, 66 file exclusions) globally disables
  `Metrics/ClassLength`, `Metrics/ModuleLength`, `Metrics/BlockLength`, `Metrics/ParameterLists`,
  `Metrics/BlockNesting`, and `Style/FetchEnvVar`.
- **Required direction**: Re-enable size/complexity cops (and `Style/FetchEnvVar`) incrementally
  with bounded baselines so new god classes cannot accumulate unchecked.

## Acceptance Criteria

- Zero `Auth::Org` controllers subclass `Auth::App` controllers, and no Org endpoint shares an
  `auth_app_*` rate-limit scope, App view, or `sign.app.*` translation key.
- `BaseAuthAdmissionCoordinator` is decomposed into cohesive collaborators with clear lock
  ownership.
- `VisaAppOidcAuthorizationResultFinalizer` no longer serves Org from under `Visa::App::`; dead
  `BaseFapiAuthorizationResponse` is removed.
- RuboCop size/complexity guards prevent new >300–400 LOC god classes without explicit
  justification.
