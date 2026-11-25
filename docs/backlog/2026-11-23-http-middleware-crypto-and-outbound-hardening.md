# HTTP Middleware Ordering, Cache/Framing Headers, Crypto Separation, and Outbound Network Hardening

Status: Open (recorded from read-only code audit on 2026-11-23).
Owner: Access.
Baseline: `72009faeee9c67eb0c73d704cbfe77223377d6f9` plus working tree.
Standards: OWASP ASVS 5.0 (V3.3, V3.4, V4.1, V5.2, V8.2, V11.2, V11.3, V11.4, V12.3, V13.2).
Related: [`2026-11-22-security-audit-uncached-outbound-jwks-fetch.md`](2026-11-22-security-audit-uncached-outbound-jwks-fetch.md), [`2026-11-21-host-cookie-prefix-production-parity.md`](2026-11-21-host-cookie-prefix-production-parity.md), [`2026-11-10-core-security-review-followups.md`](2026-11-10-core-security-review-followups.md), [`2026-11-22-security-audit-low-findings.md`](2026-11-22-security-audit-low-findings.md).

## Scope

Consolidates edge/middleware ordering, request-body and outbound-response size limits, JWKS cache-busting DoS across five active JWKS clients, SSRF destination range gaps, cryptographic key-separation / constant-time / SHA-1 fixes, `Cache-Control: no-store` / framing gaps, and non-production environment configuration parity. The Governance push verifier was removed on 2026-11-23; its cache finding is closed, and no pull replacement is implemented.

## Findings

### 1. [High] Unauthenticated JWKS Cache-Busting & Outbound HTTPS Amplification DoS (5 Active JWKS Clients)
- **Locations**:
  - `app/values/jump_rt_return_verifier.rb:117-118, 132`
  - `app/adapters/base_relying_party_jwks_client.rb:44-45, 73`
  - `app/adapters/external_authentication/apple_notification_jwks_cache.rb:25` (with `apple/notifications_controller.rb:30` using fail-open `rate_limit_store`)
  - `app/lib/external_sign_in/entra_jwks_cache.rb:30`
  - `lib/external_authentication_infrastructure_omniauth_google_oidc_enforcement.rb:118`
- **Mechanism**: The four active clients other than Apple can evict or bypass the global JWKS cache and perform synchronous outbound HTTPS fetches on unknown `kid` values without a refresh cooldown (per-`kid` negative caching is bypassed by random `kid` values). Apple notification key retrieval can invalidate its shared cache entry and fetch synchronously.
- **Required fix**: Enforce positive caching and a shared refresh cooldown across active JWKS clients so forged random `kid` values do not evict valid cached keys or trigger repeated outbound fetches. The retired Governance push verifier is not part of this remediation.

### 2. [High] `RequestBodySizeLimit` Bypass via Unnormalized `PATH_INFO` & Uncovered OAuth/Form Endpoints
- **Locations**: `lib/request_body_size_limit.rb:18-21, 33-36`, `app/controllers/concerns/oauth_authorize_request_size_limit.rb:20-26`
- **Mechanism**: Exact hash lookup on raw `env["PATH_INFO"]` misses `POST /oauth/par/`, `POST //oauth/par`, and `POST /oauth/introspect/`, letting Rack buffer and parse unbounded bodies before controller refusal. `POST /oauth/token`, `POST /oauth/revoke`, `POST /oauth/authorize`, and HTML form endpoints are excluded completely; `OauthAuthorizeRequestSizeLimit` checks query strings only, ignoring `POST /oauth/authorize` bodies.
- **Required fix**: Normalize `PATH_INFO` (matching router slash normalization) before lookup, enforce bounded raw body limits on `/oauth/token`, `/oauth/revoke`, `/oauth/authorize` (POST), and general form POST endpoints before Rack parameter parsing.

### 3. [Medium] `TrustedForwardedHeaders` Ordered After `HostAuthorization`, `SSL`, and `AccessPersonalResponseCacheControl`
- **Locations**: `config/application.rb:148-154, 162-166`, `lib/trusted_forwarded_headers.rb:21-24`, `config/environments/production.rb:197, 201`
- **Mechanism**: In production (`public_file_server.enabled = false`), `TrustedForwardedHeaders` inserts before `ActionDispatch::Executor`, after `AccessPersonalResponseCacheControl` (`0`), `HostAuthorization`, `AssumeSSL`, and `SSL`. Untrusted peers reach those early middlewares with unstripped `X-Forwarded-Host` / `X-Forwarded-Proto`.
- **Required fix**: Insert `TrustedForwardedHeaders` at index `0` (before all host/SSL/cache-control middlewares).

### 4. [Medium] Direct `secret_key_base` Reuse Without KDF/Domain Separation, PBKDF2-SHA1 Default, Non-Constant-Time Comparisons, and Fail-Open Checks
- **Locations**:
  - Direct `secret_key_base` HMAC reuse: `app/services/identity_totp_ceremony_candidate_store.rb:114`, `app/services/identity_secret_credential_ceremony_candidate_store.rb:116-117` (also uses `:` delimiter concatenation), `app/values/sign_secret_lookup_digest.rb:10, 14`
  - PBKDF2-HMAC-SHA1 default: `app/services/outbound_sensitive_payload.rb:160-163` (`ActiveSupport::KeyGenerator.new(secret)` omits `hash_digest_class: OpenSSL::Digest::SHA256`)
  - Non-constant-time `==` on digests/nonces: `app/services/identity_one_time_reveal.rb:90, 95, 145`; `sid_digest ==` in `base_app_email_registrations_controller.rb:128`, `base_app_telephone_registrations_controller.rb:126`, `base_app_telephone_registration_passkeys_controller.rb:88`, `base_app_email_sign_ins_controller.rb:151`, `cancellations_controller.rb:101`
  - Fail-open blank expectations & unhandled nil parse: `lib/jit_security_turnstile_verifier.rb:139-141, 166-172` (blank expected hostname/action/cdata skips check; `Time.zone.parse` returning `nil` raises `NoMethodError`)
  - Unbounded regex input: `lib/jit_utils_email_validator.rb:25-29`, `app/lib/identifier_blind_index.rb:18-24` (no max length before `URI::MailTo::EMAIL_REGEXP`)
- **Required fix**: Derive dedicated domain-separated keys (or dedicated credentials for persisted digests like `SignSecretLookupDigest`), pass `hash_digest_class: OpenSSL::Digest::SHA256` (or SHA-384) to `KeyGenerator`, replace secret/digest `==` with `secure_compare`, fail closed when Turnstile expected fields are blank or `challenge_ts` is unparseable, and cap email length before regex matching.

### 5. [Medium] Unbounded Outbound HTTP Response Bodies & `JumpRtIssuer` Private-IP Range Gaps
- **Locations**:
  - No body size limit: `app/adapters/oidc_backchannel_logout_client.rb:23`, `app/lib/external_sign_in/entra_jwks_cache.rb:51`, `lib/external_authentication_infrastructure_omniauth_google_oidc_enforcement.rb:132`, `lib/jit_security_turnstile_verifier.rb:107`
  - Post-buffering size check only: `app/adapters/external_authentication/apple_notification_jwks_cache.rb:45-47`, `app/services/client_auth_api_client.rb:41-42`
  - Incomplete private-IP check: `app/lib/jump_rt_issuer.rb:145-154` (misses RFC 6598 CGNAT `100.64.0.0/10`, `0.0.0.0/8`, Azure IMDS `168.63.129.16`, `198.18.0.0/15`, multicast/reserved `224.0.0.0/4` & `240.0.0.0/4`, `.test`/`.example`/`.invalid`)
- **Required fix**: Enforce streaming `on_data` byte caps across all outbound HTTP clients and align `JumpRtIssuer` IP/host denial with `OutboundHttp::ConnectionAdapterPort`.

### 6. [Medium/Low] `Cache-Control: no-store`, Framing, Staging Encryption, Middleware Health, and `RuntimeRole` Gaps
- **Locations**:
  - `lib/access_personal_response_cache_control.rb:6-11, 47-56` (omits Auth `/verification*`, `/social/link_*`, and Visa `/oauth/{userinfo,introspect,revoke}`, `/oidc/{logout*,session_status}`, `/verification/completion`, `/dbsc/session`, `/edge/v0/token/*`, `/api/v0/sensitive_admission*`)
  - `app/services/api_problem_exceptions_app.rb:37-41` (sets `no-store` only on 404, not 400/401/403/405/422/500/503)
  - `app/controllers/auth/{app,org}/step_up_passkeys_controller.rb:14, 20` (`ensure_fqdn_gate_first!` runs before `apply_default_no_store`; omits `frame-ancestors 'none'`, as does `base_step_up_completion.rb`)
  - Six Auth controllers inheriting `::ApplicationController` directly omit `DefaultNoStore` (`settings_passkeys`, `social/link_starts`, `social/link_handoffs`, `base_app_email_registration_passkeys`, `base_app_google_registration_steps`, `sign/oidc_handoffs`)
  - `app/controllers/auth/{app,org}/step_up_admissions_controller.rb` omit explicit `AUTHENTICATION_MODE` constant
  - `config/application.rb:172`: `if %w(test production development).include?(Rails.env)` skips `ActiveRecord::Encryption` in custom envs like `staging`
  - `lib/fqdn_availability_middleware.rb:9-12`: does not exempt `HealthProbePaths` (returns 503 for `/health/*` on disabled FQDN)
  - `lib/runtime_role.rb:116-119`: `VISA_OP_PREFIXES` omits `step_up_completions` and `dbsc/sessions` (404s under split `op-base-{app,org}` roles)

## Acceptance Criteria

- Forged unknown `kid` requests do not clear cached JWKS or trigger outbound fetches inside the cooldown window; outbound clients abort oversized responses while streaming.
- `TrustedForwardedHeaders` runs at middleware index `0`; `RequestBodySizeLimit` normalizes paths and bounds all OAuth/form POST endpoints.
- Every personal/ceremony endpoint and its error/503 responses carry `Cache-Control: private, no-store`; Step-Up pages send `frame-ancestors 'none'`.
- `secret_key_base` is not directly reused as an HMAC key, `KeyGenerator` uses SHA-256+, secret/digest comparisons use `secure_compare`, and Turnstile fails closed on blank expectations or invalid `challenge_ts`.
- `ActiveRecord::Encryption` configures cleanly in non-dev/staging environments; `FqdnAvailabilityMiddleware` exempts health probes; `VISA_OP_PREFIXES` includes `step_up_completions` and `dbsc/sessions`.
