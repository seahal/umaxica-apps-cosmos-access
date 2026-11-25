# Repository Invariant Debt: `ENV.fetch` Defaults, NULL-Timestamp State Branching, `Rails.env` Security Drift, and Thread Safety

Status: Open (recorded from read-only sustainability audit on 2026-11-23).
Owner: Access.
Baseline: `72009faeee9c67eb0c73d704cbfe77223377d6f9` plus working tree.
Governing rules: `AGENTS.md`, `adr/env-fetch-without-default.md`, `generic/fail-fast.mdc`, `generic/no-silent-fallback.mdc`, `generic/no-test-only-code.mdc`.
Related: [`2026-11-22-security-audit-low-findings.md`](2026-11-22-security-audit-low-findings.md), [`2026-11-21-host-cookie-prefix-production-parity.md`](2026-11-21-host-cookie-prefix-production-parity.md).

## Scope

Consolidates repository-wide invariant violations surfaced during the 2026-11-23 sustainability audit: code-side `ENV` defaults, dual-source-of-truth NULL lifecycle timestamp branching, environment-switched security postures in `app/`/`lib/`, and unsynchronized mutable module state.

## Findings

### 1. [Medium] Dual Source of Truth: 91 NULL-Timestamp State Branches Across 50 Files
- **Locations**:
  - `db/op_base_app_structure.sql` (59 nullable lifecycle `*_at` columns, 24 nullable state/outcome/reason columns)
  - `db/op_base_org_structure.sql` (46 nullable lifecycle `*_at` columns, 20 nullable state/outcome/reason columns)
  - 91 code branches/queries across 50 files in `app/` checking `where(revoked_at: nil)`, `where(consumed_at: nil)`, `base_finalized_at.present?`, `canceled_at.present?`, etc., alongside or instead of explicit NOT NULL `status` / `status_id` columns.
  - *(Note: all 24 boolean columns across all 15 schemas are already NOT NULL — compliant.)*
- **Risk**: Violates `AGENTS.md` ("NULL must not encode a state, decision or third boolean value; code must not branch on whether a persisted column is NULL") and allows `status` and `*_at` to diverge under concurrent transitions or partial rollbacks.
- **Required direction**: Audit and migrate active lifecycle queries/predicates to branch exclusively on explicit NOT NULL status columns (treating `*_at` timestamps as pure metadata), starting with hot authentication/token/grant models (`ClientToken`, `OperatorToken`, `OpAppGrant`, `OpOrgGrant`, OIDC authorization transactions).

### 2. [Medium] 29 `Rails.env.*` Security-Posture Branches Inside `app/` and `lib/`
- **Locations**: 29 `Rails.env.{production,development,local}?` branches in `app/` and `lib/`, notably:
  - `app/services/sign_risk_emitter.rb:88`, `app/services/sign_risk_enforcer.rb:73`
  - `app/values/rate_limit_profiles.rb:19, 37`
  - `app/controllers/concerns/sign_dbsc_registration_endpoint.rb:170`
  - `app/values/core_cookie_options.rb:20`
  - `lib/jit_security_jwt_registry.rb:426`
- **Risk**: Production executes different security rules (cookie `Secure` flags, DBSC header attributes, rate-limit thresholds, risk enforcement, JWT kid validation) than test and development, allowing production-only regressions to pass CI unnoticed.
- **Required direction**: Replace `Rails.env.*` conditionals in domain/security logic with explicit configuration objects initialized per environment so integration tests can exercise production security postures directly.

### 3. [Low/Medium] Code-Side `ENV.fetch` Defaults (12 Production/Config + 44 Test) & `ENV[...] ||=` (8 Places)
- **Locations**:
  - **Security-relevant production code**: `app/services/sign_risk_engine.rb:45` (`ENV.fetch("IP_ANOMALY_REVOKE_ENABLED", "false")`)
  - Other non-test Ruby/config: `app/controllers/concerns/social_callback_guard.rb:125` (dead concern), `lib/local_environment.rb:14`, `config/application.rb:216-217` (`SMS_PROVIDER`, `AWS_REGION`), `config/environments/development.rb:246`, `config/environments/production.rb:69`, `config/environments/test.rb:146`, `config/puma.rb:45`, `config/database.yml:29` (`RAILS_MAX_THREADS`), `config/queue.yml:16, 72` (`JOB_CONCURRENCY`)
  - `ENV[...] ||=` assignments in `config/boot.rb`, `config/initializers/jwt.rb`, `config/initializers/rack_timeout.rb`
  - 44 `ENV.fetch(..., default)` occurrences in `test/`
- **Required direction**: Replace required reads with one-argument `ENV.fetch("NAME")` and optional reads with `ENV["NAME"]` + explicit nil branch per `adr/env-fetch-without-default.md`, and add a static guard (or enable RuboCop enforcement) preventing regressions.

### 4. [Low] Unsynchronized Mutable Module State in `JitSecurityJwtRegistry` & Test `const_get` Coupling
- **Locations**:
  - `lib/jit_security_jwt_registry.rb:64, 96`: `@issuers = records` / `@issuers ||= configure!` with `# rubocop:disable ThreadSafety/ClassInstanceVariable` (unsynchronized under multi-threaded Puma if `reload!` races with concurrent reads)
  - `FIXED_ID_SEED_CACHE` test mutations via `ApplicationRecord.send(:const_get, :FIXED_ID_SEED_CACHE).clear` (36 `eval`/`instance_variable_get/set` occurrences across `test/`)
- **Required direction**: Store `@issuers` in a `Concurrent::AtomicReference` (matching `OidcClientRegistry::CLIENTS_CACHE`) so reads and `reload!` are lock-free and thread-safe without `rubocop:disable`.

## Acceptance Criteria

- Zero `ENV.fetch(..., default)` violations remain in `app/`, `lib/`, and `config/` (especially `IP_ANOMALY_REVOKE_ENABLED`).
- Hot authentication/token/grant lifecycle predicates branch on explicit NOT NULL status columns rather than `*_at IS NULL`.
- Security posture settings (cookie `Secure`, DBSC attributes, risk enforcement, rate-limit profiles) are driven by explicit configuration rather than scattered `Rails.env.*` checks in `app/`/`lib/`.
- `JitSecurityJwtRegistry` uses `Concurrent::AtomicReference` with no `ThreadSafety/ClassInstanceVariable` disable.
