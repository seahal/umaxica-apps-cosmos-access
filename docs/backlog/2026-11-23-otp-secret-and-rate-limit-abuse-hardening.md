# OTP, Secret, OAuth Authorize, and Endpoint Rate-Limit Abuse Hardening

Status: Requested remediation implemented and verified on 2026-12-01; broader findings remain
open. Owner: Access (`auth`, `visa`).
Baseline: `72009faeee9c67eb0c73d704cbfe77223377d6f9` plus working tree. Standards: OWASP ASVS 5.0
(V2.4, V4.1, V16.5), NIST SP 800-63B-4 (§5.1.1, §5.1.3.2, §5.2.2). Related:
[`2026-10-22-login-rate-limit-guarantees.md`](2026-10-22-login-rate-limit-guarantees.md),
[`2026-10-22-step-up-email-otp-delivery-limits.md`](2026-10-22-step-up-email-otp-delivery-limits.md),
[`2026-11-18-security-review-request-budgets.md`](2026-11-18-security-review-request-budgets.md),
[`2026-11-22-security-audit-low-findings.md`](2026-11-22-security-audit-low-findings.md).

## Scope

Consolidates anti-automation, unauthenticated lockout DoS, cooldown/attempt bypass, Valkey
key-injection, signing-oracle, and missing endpoint rate-limit findings across Auth and Visa
controllers.

## Findings

### 1. [High] OAuth Authorize Rate Limiter: Global `"anonymous"` Lockout DoS, Valkey Key Injection, Rule Disclosure, and `UnknownFormat` Crash

- **Location**: `app/controllers/concerns/oauth_authorize_rate_limit.rb:55-62, 106-157` (and
  `app/controllers/concerns/rate_limit.rb:57-64`)
- **Mechanism**:
  - Unauthenticated requests without a session share one global `"anonymous"` bucket
    (`rate-limit:oauth_authorize:browser_client:<surface>:anonymous:<client_id>`), enabling a single
    cookie-less attacker to lock out all signed-out users from starting sign-in.
  - Raw unvalidated `params[:client_id]` (up to 2,048 bytes, including `:`) and
    `params[:redirect_uri]` host are interpolated verbatim into Valkey keys
    (`client_redirect_host`), causing unbounded Valkey key growth and delimiter key injection;
    rotating IPs can also exhaust the global `client_redirect_host` bucket for valid clients.
  - 429 responses emit `X-RateLimit-Layer: rails`, `X-RateLimit-Rule: oauth_authorize_#{bucket}`,
    and JSON `rule:` (contradicting `rate_limit.rb:10-14`).
  - `respond_to` handles only `format.json` and `format.html` with no `format.any` fallback, raising
    `ActionController::UnknownFormat` on `Accept: text/plain` or `application/xml`.
- **Required fix**: Scope anonymous buckets per IP/network rather than a single global `"anonymous"`
  key, hash or restrict `client_id`/`redirect_uri` keys to registered clients only, remove
  `X-RateLimit-Layer`/`X-RateLimit-Rule` and JSON `rule` disclosure, and add `format.any` fallback
  in both `oauth_authorize_rate_limit.rb` and `rate_limit.rb`.

### 2. [High] Step-Up Email OTP Cooldown & Attempt-Limit Reset via Cancel + Unbounded Delivery + Assurance Conflation

- **Locations**:
  - `app/services/base_step_up_email.rb:6-7, 46-80`
  - `app/models/concerns/step_up_email_challenge.rb:27, 54-79`
  - `app/operations/base_step_up_code_issuer.rb:83-86`
  - `app/values/base_step_up_method_policy.rb:8`
  - `app/controllers/auth/app/step_up_passkeys_controller.rb:21-24, 41-61, 76-97`
- **Mechanism**:
  - `BaseStepUpEmail#bind_record!` resets `attempt_count: 0` and `email_code_issued_at: nil`
    whenever a new ceremony binds after `POST /verification/cancel`, bypassing both the 60s
    `RESEND_WINDOW` and 5-attempt cap.
  - Step-up Email OTP has no `EmailOtpVerificationFailureBudget` and no sustained
    per-destination/per-account delivery cap (only IP `5/min`); step-up TOTP (`verify_totp`) has no
    Access-side per-ceremony failure budget.
  - Email OTP emits the exact same `STEP_UP_ACR` (`"https://visa.umaxica.app/acr/reauthentication"`)
    as a UV WebAuthn passkey, even though Email OTP does not satisfy NIST SP 800-63B-4 §5.1.3.2 AAL2
    OOB requirements.
- **Required fix**: Key step-up email resend cooldown, delivery quota, and verification failure
  budgets by account/destination across cancellations (never reset on cancel), add Access-side
  failure budgets for step-up TOTP, and distinguish Email OTP assurance from WebAuthn (or restrict
  step-up to phishing-resistant / AAL2-compliant methods per policy).

### 3. [Medium] Email Sign-In OTP Cooldown Bypass via `destroy` & Mutable `updated_at` Anchor

- **Locations**:
  - `app/operations/base_app_email_sign_in_otp.rb:78-96`
  - `app/controllers/auth/app/base_app_email_sign_ins_controller.rb:103-108`
  - `app/operations/base_app_email_registration_otp_operation.rb:72`
  - `app/operations/base_app_telephone_registration_otp.rb:83`
- **Mechanism**: Cancelling via `destroy` sets `otp_cancelled_at`, after which `issue_locked`
  queries `where(otp_cancelled_at: nil)`, skips the 30s `SEND_COOLDOWN`, and immediately sends a new
  OTP. All three OTP issuers compare `updated_at` instead of an immutable `otp_issued_at` timestamp.
- **Required fix**: Track an explicit `otp_issued_at` (and enforce cooldown across cancelled
  attempts on the same ceremony/destination).

### 4. [Medium] Missing Rate Limit on Email Registration `update`, Pre-Turnstile Victim Lockout DoS, and `SignSecretVerify` Lockout Race

- **Locations**:
  - `app/controllers/auth/app/base_app_email_registrations_controller.rb:20-32, 66, 81-91`
  - `app/controllers/auth/app/base_app_email_sign_ins_controller.rb:23-35, 70`
  - `app/controllers/auth/app/base_app_telephone_registrations_controller.rb:17-29, 64`
  - `app/controllers/auth/app/sign/in/secrets_controller.rb:25-33, 49-50, 99-108`
  - `app/services/sign_secret_verify.rb:21, 70-80`
- **Mechanism**:
  - `BaseAppEmailRegistrationsController` omits `update` from its IP `rate_limit`.
  - All three OTP controllers and `SecretsController` debit per-destination / per-identifier rate
    limits in `before_action` **before** Turnstile and input validation, letting unauthenticated
    bots lock out arbitrary victim accounts/addresses for 1–10 minutes without solving Turnstile.
  - `BaseAppTelephoneRegistrationsController` omits constant-floor response timing
    (`EmailOtpResponseTiming` / `MinimumResponseBudget`).
  - `SignSecretVerify#call:21` handles blank secret input outside `@secret_credential.with_lock`,
    mutating `failure_count` and revoking credentials unsynchronized.
- **Required fix**: Add IP throttling to email registration `update`, move destination/identifier
  budget debits after Turnstile + basic input validation (keeping IP burst before Turnstile), add
  constant-floor timing to telephone registration, and move blank-secret handling inside the lock
  (or refuse blank input without consuming lockout attempts).

### 5. [Medium] Unauthenticated PS256 Signing Oracle on `social/link_starts`, Missing Endpoint Rate Limits, and Step-Up Callback Ordering

- **Locations**:
  - `app/controllers/auth/app/social/link_starts_controller.rb:6, 23-47`
  - `app/controllers/auth/app/social/link_handoffs_controller.rb`
  - `app/controllers/auth/app/base_app_email_registration_passkeys_controller.rb`
  - `app/controllers/auth/app/sign/oidc_handoffs_controller.rb` (and `org`)
  - `app/controllers/visa/app/oidc/session_statuses_controller.rb` (and `org`)
  - `app/controllers/visa/app/api/v0/sensitive_admissions_controller.rb` (and `org`)
  - `app/controllers/visa/app/api/v0/sensitive_admission_sessions_controller.rb` (and `org`)
  - `app/controllers/auth/app/step_up_passkeys_controller.rb:14-24` &
    `app/controllers/auth/org/step_up_passkeys_controller.rb:14-24`
- **Mechanism**:
  - `Auth::App::Social::LinkStartsController` has no `RateLimit`, no `FqdnAvailabilityGate`, and no
    `DefaultNoStore`; any unauthenticated caller passing a 21-char `flow_id` and `flow_version=0`
    triggers unlimited PS256 RSA-3072 JWT signing with `AUTH_APP`'s private key.
  - The 7 listed endpoint families have no `RateLimit` at all.
  - Both `StepUpPasskeysController`s run `before_action :load_step_up_passkey_ceremony` (DB query)
    **before** `rate_limit` and lack `rescue_from RateLimit::CounterUnavailable` (unhandled 500 when
    Valkey is down).
- **Required fix**: Gate and rate-limit `Social::LinkStartsController` (and verify whether it
  requires an authenticated/bound ceremony before signing), add fail-closed `RateLimit` to the 7
  uncovered endpoint families, run `rate_limit` before DB lookups on `StepUpPasskeysController`, and
  rescue `RateLimit::CounterUnavailable` as 503.

## Acceptance Criteria

- Cookie-less traffic cannot exhaust a shared `"anonymous"` authorize bucket or inject arbitrary
  Valkey keys; 429 responses leak no layer/rule names and handle arbitrary `Accept` headers cleanly.
- Cancelling and restarting step-up email OTP or email sign-in OTP does not reset resend cooldowns
  or verification attempt limits.
- Unsolved Turnstile requests do not debit victim destination/identifier rate-limit buckets.
- `Social::LinkStartsController` and the 7 uncovered endpoints enforce fail-closed rate limits
  before expensive DB or signing work.

## Requested remediation status (2026-12-01)

- Finding 1 is implemented: the anonymous OAuth authorize bucket is scoped to the browser/IP,
  attacker-controlled key components are bounded and hashed, rate-limit layer/rule details are no
  longer returned, and unsupported response formats receive the generic fallback.
- The requested cancellation/cooldown fix in finding 2 is implemented: rebinding Step-Up Email
  preserves its failure and issue-time facts. The remaining Step-Up delivery quotas and assurance
  policy in that broader finding are still open.
- Finding 3 is implemented with immutable OTP issue timestamps and cancellation-independent
  cooldown checks.
- The requested email-registration `update` throttle, post-Turnstile telephone destination budget,
  telephone response timing, Step-Up rate-limit ordering/unavailable response, and secret verification
  lock fix in finding 4 are implemented. The separate sign-in and secret-controller destination
  budget ordering findings remain open.
- The requested `Social::LinkStartsController` rate limit and unavailable-counter response in
  finding 5 are implemented. The other listed endpoint families remain open.
- OTP delivery suppression now emits a structured event containing only a reason code. Regression
  tests cover the requested boundaries and log redaction.

The requested OTP, rate-limit, secret verification and social-link regression group passed against
the disposable PostgreSQL test cluster (141 runs, 3,430 assertions).

The backlog remains open for the explicitly listed endpoint, quota, and assurance gaps outside the
requested remediation set.
