# Security audit Low-severity findings (2026-11-22)

Status: open (Low findings from 2026-11-22 security audit).
Baseline: `eda79a9a2e3899f47aab3b547fb4e4d00a38e496` plus working tree.
Related: [`2026-11-10-omniauth-apple-upstream-hardening.md`](2026-11-10-omniauth-apple-upstream-hardening.md),
[`adr/env-fetch-without-default.md`](../../adr/env-fetch-without-default.md).

## 1. Missing controller `rate_limit` on email sign-up OTP verification (`update`)

- **Location**: `app/controllers/auth/app/base_app_email_registrations_controller.rb:20-32`, `81-91`
- **Detail**: `ip_burst` `rate_limit` specifies `only: :create` (line 24), whereas
  `BaseAppEmailSignInsController` and `BaseAppTelephoneRegistrationsController` apply `ip_burst` to
  `only: %i(create update)`.
- **Remediation**: Change `only: :create` to `only: %i(create update)`.

## 2. Missing controller `rate_limit` on cryptographic Visa API and handoff endpoints

- **Locations**:
  - `app/controllers/visa/app/api/v0/sensitive_admissions_controller.rb:8-17`
  - `app/controllers/visa/org/api/v0/sensitive_admissions_controller.rb:8-17`
  - `app/controllers/visa/app/api/v0/sensitive_admission_sessions_controller.rb:9-18`
  - `app/controllers/visa/org/api/v0/sensitive_admission_sessions_controller.rb:9-18`
  - `app/controllers/visa/app/oidc/session_statuses_controller.rb:7-20`
  - `app/controllers/visa/org/oidc/session_statuses_controller.rb:7-20`
  - `app/controllers/auth/app/sign/oidc_handoffs_controller.rb:7-14` (and `auth/org/sign/oidc_handoffs_controller.rb`)
- **Detail**: Unlike `Visa::IntrospectionsController` and `RevocationCommandsController`, these
  controllers declare no `rate_limit` despite performing asymmetric `private_key_jwt` / DPoP
  verification and primary-writer DB queries per request.
- **Remediation**: Add `include ::RateLimit` and explicit IP-based `rate_limit` bounds.

## 3. `OidcEndSessionRequest` infers realm from `request.host` instead of controller surface

- **Locations**: `app/services/oidc_end_session_request.rb:158-171`,
  `app/controllers/concerns/sign_oidc_logout.rb:71`, `config/routes/visa.rb:11-16`
- **Detail**: `resource_type_for_request` compares `request.host` to
  `OidcIssuer.host_for_resource_type("operator")` and falls back to `"client"` on mismatch. Org
  logout requests arriving on alternate routed hosts (`visa.org.localhost` or a distinct
  `PUBLIC_VISA_STAFF_URL`) silently validate against `"client"`.
- **Remediation**: Pass `resource_type: oidc_logout_realm.fetch(:resource_type)` explicitly from
  `SignOidcLogout#handle_oidc_end_session_request` and remove host-based inference.

## 4. Unvalidated `params[:surface]` interpolated into `routes.public_send`

- **Location**: `app/resolvers/redirects_navigation_target_resolver.rb:5-18`, `54-56`
- **Detail**: `params[:surface]` is interpolated into `"auth_#{...}_sign_in_path"` and
  `"auth_#{...}_sign_in_check_path"` and invoked with `routes.public_send` without allowlist
  validation.
- **Remediation**: Validate `surface` against a frozen allowlist (`%w[app org]`) or replace
  `public_send` with an explicit `case` dispatching to literal route helper methods.

## 5. Fragile Basic Auth middleware ordering on `Rswag::Api` and `Rswag::Ui` engines

- **Locations**: `config/initializers/rswag_api.rb:29-33`, `config/initializers/rswag_ui.rb:50-54`
- **Detail**: Both initializers append `Rack::Auth::Basic` using `Engine.middleware.use(...)`. That
  currently precedes `Rswag::*::Middleware` only due to initializer load order; a gem update or
  reorder could place Basic Auth *after* the short-circuiting response middleware.
- **Remediation**: Use `insert_before 0, Rack::Auth::Basic, ...` in `rswag_api.rb`, `rswag_ui.rb`,
  `blazer.rb`, and `pghero.rb`.

## 6. Global `OmniAuth::Strategies::Apple` patch does not pin `[:RS256]`

- **Locations**: `config/initializers/omniauth_apple_nonce_enforcement.rb:7`,
  `lib/external_authentication_infrastructure_omniauth_apple_nonce_enforcement.rb:4-20`
- **Detail**: `BaseAppAppleRegistrationOauth::Strategy` pins `[:RS256]` in `verify_signature!`,
  but the global `OmniAuth::Strategies::Apple` patch does not (noted by inline FIXME).
- **Remediation**: Move the `[:RS256]` allowlist override into
  `ExternalAuthenticationInfrastructureOmniauthAppleNonceEnforcement`.

## 7. `ENV.fetch` calls with code-side fallback defaults

- **Locations**:
  - `config/application.rb:216-217` (`SMS_PROVIDER`, `AWS_REGION`)
  - `config/environments/production.rb:69` (`RAILS_LOG_LEVEL`)
  - `config/environments/development.rb:248` (`SMS_PROVIDER`)
  - `config/environments/test.rb:146` (`LOG_LEVEL`)
  - `config/database.yml:29` (`RAILS_MAX_THREADS`)
  - `config/puma.rb:45` (`PORT`)
  - `config/queue.yml:16`, `72` (`JOB_CONCURRENCY`)
  - `app/services/sign_risk_engine.rb:45` (`IP_ANOMALY_REVOKE_ENABLED` defaulting to `"false"`)
  - `app/controllers/concerns/social_callback_guard.rb:125` (`ENV.fetch(key, nil)`)
  - `lib/local_environment.rb:14` (`UMAXICA_ENV_FILE`)
- **Remediation**: Replace with one-argument `ENV.fetch("NAME")` for required settings or
  `ENV["NAME"]` with explicit `nil` handling per `adr/env-fetch-without-default.md`.

## 8. Production `Rack::Deflater` compresses `application/json` (BREACH surface)

- **Location**: `config/environments/production.rb:212-224`
- **Detail**: `Rack::Deflater` excludes `text/html` against BREACH, but includes
  `application/json` (line 216), exposing authenticated JSON responses that combine attacker input
  and secrets to TLS compression side-channels.
- **Remediation**: Remove `application/json` from `Rack::Deflater` or restrict it with an `:if`
  predicate to public, non-secret responses.

## 9. Active Record Encryption setup skipped for non-standard `Rails.env` names

- **Location**: `config/application.rb:172-178`
- **Detail**: Guarding `JitSecurityActiveRecordEncryptionKeyProvider.fetch` behind
  `if %w(test production development).include?(Rails.env)` silently bypasses the fail-closed check
  if the app boots under another environment name (such as `staging` or `preview`).
- **Remediation**: Remove the environment-name `if` guard so the provider executes in every
  environment.

## 10. Configuration and operational hygiene

- **Blazer write-role DB access and disabled audit (dev-only)**: `config/blazer.yml:8-13` builds
  the primary connection from the writable app DB role without URI-encoding `config[:password]`,
  and `config/initializers/blazer.rb:11` sets `Blazer.audit = false`. Point Blazer to a read-only
  role and URI-encode credentials if dev databases hold sensitive or shared data.
- **`.gitignore` missing `.env.*` variants**: `.gitignore:1` has a leading typo (`I#`) and line 12
  (`#/env*`) is commented out; files such as `.env.production` or `.env.staging` are not ignored.
  Add `/.env.*` (with `!/.env*.erb` if needed) and fix line 1.
- **Unconditional `*.localhost` route constraints and retired `com` entries in `RuntimeRole`**:
  `config/routes/*.rb` include `*.localhost` in all environments (reachable in production only on
  the 4 health-probe paths excluded by `config.host_authorization` in `production.rb:197`), and
  `lib/runtime_role.rb:92, 140-170` retains retired `com` and non-Access families. Gate
  `*.localhost` on `Rails.env.local?` and prune retired entries when tests no longer depend on them.
