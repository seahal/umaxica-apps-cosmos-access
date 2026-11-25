# Middleware Ordering and Security Audit (Access)

Status: Open (recorded on 2026-11-23; companion entries exist in Cockpit, Press, and Sphere).
Owner: Access.
Baseline: `72009faeee9c67eb0c73d704cbfe77223377d6f9` plus working tree.
Standards: OWASP ASVS 5.0 (V3.4, V4.1, V5.2, V8.2).
Related: [`2026-11-23-http-middleware-crypto-and-outbound-hardening.md`](2026-11-23-http-middleware-crypto-and-outbound-hardening.md).

## Findings Confirmed in Access

### 1. [Medium] `TrustedForwardedHeaders` Runs After `HostAuthorization`, `SSL`, and `AccessPersonalResponseCacheControl`
- **Locations**:
  - `config/application.rb:148-154, 162-166`
  - `lib/trusted_forwarded_headers.rb:21-39`
  - `config/environments/production.rb:197, 201`
- **Observed ordering in production** (`public_file_server.enabled = false`):
  `TrustedForwardedHeaders` inserts before `ActionDispatch::Executor`, placing it **after** `AccessPersonalResponseCacheControl` (`0`), `VisaCspReportResponseBoundary` (`0`), `ActionDispatch::HostAuthorization`, `ActionDispatch::AssumeSSL`, and `ActionDispatch::SSL`.
- **Impact**:
  - Untrusted direct peers reach `HostAuthorization`, `SSL`, and `AccessPersonalResponseCacheControl` with unstripped `X-Forwarded-Host` / `X-Forwarded-Proto` / `X-Forwarded-For` / `CF-Connecting-IP`.
  - On 403 responses from `HostAuthorization`, `AccessPersonalResponseCacheControl` evaluates unstripped `X-Forwarded-Host`.
  - In any non-production or staging deployment with `force_ssl = true` and `assume_ssl = false`, `ActionDispatch::SSL` can redirect `/health/*` (exempted from `HostAuthorization`) to an attacker-supplied `X-Forwarded-Host`.
- **Required fix**: Insert `TrustedForwardedHeaders` at index `0` (outermost, ahead of `AccessPersonalResponseCacheControl`, `VisaCspReportResponseBoundary`, `HostAuthorization`, and `SSL`) and verify effective order with `bin/rails middleware` in both development and production configurations.

### 2. [High] `RequestBodySizeLimit` Bypass via Unnormalized `PATH_INFO` and Uncovered OAuth/Form Endpoints
- **Locations**: `config/application.rb:158`, `lib/request_body_size_limit.rb:18-21, 33-36`
- **Observed behavior**:
  - `OAUTH_FORM_BODY_HEADERS[env["PATH_INFO"]]` performs an exact lookup without slash normalization, missing `POST /oauth/par/`, `POST //oauth/par`, and `POST /oauth/introspect/` before `Rack::MethodOverride`.
  - `POST /oauth/token`, `POST /oauth/revoke`, `POST /oauth/authorize`, and HTML form POST endpoints are excluded from pre-parser body bounds.
- **Required fix**: Normalize `PATH_INFO` before matching and cover `/oauth/token`, `/oauth/revoke`, `POST /oauth/authorize`, and form POST bodies.

### 3. [Medium] `AccessPersonalResponseCacheControl` Path Coverage Gaps
- **Locations**: `config/application.rb:164-166`, `lib/access_personal_response_cache_control.rb:6-11, 47-56`
- **Observed behavior**: Omits Auth `/verification*`, `/social/link_*`, and Visa `/oauth/{userinfo,introspect,revoke}`, `/oidc/{logout*,session_status}`, `/verification/completion`, `/dbsc/session`, `/edge/v0/token/*`, and `/api/v0/sensitive_admission*`, leaving early middleware/exception responses without guaranteed `private, no-store`.

### 4. [Low] `FqdnAvailabilityMiddleware` Blocks Health Probes & `RuntimeRoleRouteGuard` Misses Plain Rack Engines
- **Locations**: `config/application.rb:153`, `lib/fqdn_availability_middleware.rb:9-12`, `config/initializers/runtime_role_route_guard.rb`, `lib/runtime_role.rb:116-119`
- **Observed behavior**:
  - `FqdnAvailabilityMiddleware` does not exempt `HealthProbePaths` (unlike `FqdnAvailabilityGate`), returning 503 on `/health/*` when an FQDN flag is disabled.
  - `RuntimeRoleRouteGuard` prepends only to `ActionController::Base`/`API`, so plain Rack apps (`Flipper::UI`, `Coverband`, `Rswag`) bypass runtime-role checks.

## Verification Checklist

- Inspect `RAILS_ENV=production` and `RAILS_ENV=development` middleware stacks (`bin/rails middleware`) and confirm `TrustedForwardedHeaders` is at index `0`.
- Add middleware-ordering tests asserting `TrustedForwardedHeaders` precedes `AccessPersonalResponseCacheControl`, `VisaCspReportResponseBoundary`, `ActionDispatch::HostAuthorization`, and `ActionDispatch::SSL`.
- Verify normalized path matching and body caps in `RequestBodySizeLimit`, `HealthProbePaths` exemption in `FqdnAvailabilityMiddleware`, and `no-store` coverage in `AccessPersonalResponseCacheControl`.
