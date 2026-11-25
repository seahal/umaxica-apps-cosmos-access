# Wave 1 Core Security Hardening

Status: closed
Accepted by: user's Wave 1 security-hardening request, 2026-11-23.

## Purpose

Close the approved security defects at observability export, browser refresh, OAuth refresh, and
authorization finalization boundaries. Keep security checks at the owner that serializes each
decision and prove the affected behavior at its public boundary.

## Scope and exclusions

This change covers sensitive-value redaction in Lograge, Sentry, and OpenTelemetry; fixed
application-error responses; replay handling for Visa browser root refresh; DPoP key binding,
requested scope, and database-failure responses for OAuth refresh; principal-stop checks during
initial authorization finalization and browser-session resolution; and the authorization-code
issuance-time boundary.

It does not rotate OAuth refresh tokens, change `private_key_jwt` audience or type requirements,
require DBSC proof `iat`, add DPoP nonce requirements to other RP endpoints, change external
Governance/RP JWT epoch contracts, or modify `OutboundSensitivePayload`, `SignSecretVerify`, CSP
`style-src`, credentials, dependency manifests, or database schema.

## Acceptance

- AC-1: Lograge strips relative redirect queries and fragments while retaining ceremony-path
  redaction. Sentry scrubs request, exception, message, logentry, context, and breadcrumb data.
  OpenTelemetry scrubs span attributes and events before its explicit OTLP batch exporter. Hyphen
  and underscore spellings of sensitive header and attribute names are treated consistently.
- AC-2: Application-error HTML and JSON responses use a fixed localized message and preserve the
  exception's HTTP status; the handler writes no flash data and never reflects exception text.
- AC-3: After verifier authentication and the device-then-token lock, replay of a rotated browser
  root stops that device's roots, device, and grants regardless of binding mode. Current-root
  idle, DPoP, and DBSC failures retain refusal handling. Client and operator HTTP flows clear
  cookies and session state without affecting sibling devices.
- AC-4: OAuth refresh validates the stored DPoP JKT under the grant locks, accepts only valid
  requested scopes contained in the stored grant scope, preserves stored scope when omitted, and
  maps transient database failures to a structured 503 OAuth error. The existing refresh
  credential remains unchanged.
- AC-5: Initial authorization finalization rejects authentication predating applicable governance
  all-session revocation or authority-stop cutoffs. Browser-session resolution rejects roots with
  an epoch below the realm cutoff and accepts the cutoff boundary. Authorization codes may be
  redeemed at `issued_at`, not after `expires_at`, and never before issuance.

## Verification

Acceptance-to-test mapping:

| Acceptance | Existing Minitest coverage |
| --- | --- |
| AC-1 | `test/initializers/lograge_observability_test.rb`; `test/unit/security/observability_redactor_test.rb`; `test/unit/security/observability_span_scrubber_test.rb`; `test/unit/security/sentry_initializer_test.rb`; `test/unit/security/opentelemetry_initializer_test.rb` |
| AC-2 | `test/controllers/concerns/sign/error_responses_test.rb` |
| AC-3 | `test/services/op_browser_refresh_rotation_test.rb`; `test/controllers/op_browser_session_request_test.rb` |
| AC-4 | `test/services/oidc/token_exchange_service_test.rb`; `test/controllers/visa/oauth_token_rate_limit_test.rb`; `test/controllers/visa/oauth_refresh_after_stop_test.rb`; `test/services/oidc_refresh_token_issuer_result_test.rb` |
| AC-5 | `test/services/visa/app/oidc_authorization_result_finalizer_test.rb`; `test/resolvers/op_browser_session_resolver_test.rb`; `test/services/oidc/org_authorization_code_window_test.rb` |

The targeted suites passed with **174 runs, 1,597 assertions, 0 failures, 0 errors, and 0 skips**.
Changed Ruby files passed targeted RuboCop, Ruby syntax checks, and `git diff --check`. The direct
Brakeman scan reported zero warnings; Zeitwerk passed. Full commands, revision, worktree scope and
the locale check are recorded in [Wave 1 evidence](../../evidence/2026-11-23-wave1-security-hardening-B7M4.md).
