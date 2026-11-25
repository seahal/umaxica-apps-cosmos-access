# App and Org WebAuthn verifier and diagnostic checks

Date: 2026-11-19 JST. Access base HEAD: `00648fd28395836840c110255f2d2b613bea32fa`. The tests ran
with the local changes. Monitoring events and traces were checked in process.

```sh
direnv exec . env SMTP_FROM_ADDRESS_APP_OTP=app-otp@example.com \
  SMTP_FROM_ADDRESS_ORG_OTP=org-otp@example.com bin/rails test \
  test/unit/webauthn test/services/webauthn/verifier_uv_policy_test.rb \
  test/services/client_auth_passkey_authenticator_test.rb \
  test/unit/security/{webauthn_diagnostic_redaction,webauthn_invariants,filter_parameter_logging,observability_redactor,observability_span_scrubber,sentry_initializer}_test.rb \
  test/controllers/visa/oauth_pushed_authorization_requests_controller_test.rb
```

118 tests, 526 assertions, zero failures, errors or skips.

- WA-001: signed assertions from both realms pass with absent or explicit false cross-origin
  indicators. The verifier rejects cross-origin indicators and foreign top origins. An App refusal
  does not commit a credential assertion to Governance.
- WA-003: only registered UV policy objects and purpose names resolve; existing purposes still
  require UV. Checks also exercise existing signed verifier and App authorization flow cases.
- WA-005: Rails parameter filtering and the Sentry hook remove bare response fields and the
  contextual WebAuthn ID. Sentry extra data and breadcrumbs and named trace attributes are also
  scrubbed. Ordinary identifiers remain available.

The registration-only credential-ID comparison (WA-002), real browser completion and deployed
monitoring sinks remain outside this verification run.
