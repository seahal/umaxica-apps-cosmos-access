# Wave 1 Core Security Hardening Evidence

Date: 2026-11-23  
HEAD: `6cf35a3b94c8090c8e4fe6d7996fdff609109315`  
Worktree: The preceding monolith-cleanup task and Wave 1 changes were uncommitted and affected the
checks below. No commit was created.

## Acceptance results

- AC-1: Lograge, Sentry and OpenTelemetry redact sensitive values, including span events, before
  export. OpenTelemetry remains opt-in and its scrubber precedes the OTLP batch exporter.
- AC-2: Application-error responses use fixed localized text, retain the exception status and do
  not write flash data or expose exception details.
- AC-3: An authenticated replay of a rotated browser root stops its device roots, device and grants
  for each supported binding mode. Client and operator HTTP coverage confirms session and cookie
  clearing and sibling-device isolation.
- AC-4: OAuth refresh checks DPoP binding and scope narrowing, returns a temporary structured error
  for transient database failures, and preserves the existing refresh credential.
- AC-5: Finalization enforces the applicable realm and principal cutoffs; resolver and authorization
  code tests cover cutoff and issuance-time boundaries. The external organization JWT contract is
  unchanged.

## Verification

Targeted Minitest command:

```sh
direnv exec . bin/rails test \
  test/initializers/lograge_observability_test.rb \
  test/unit/security/observability_redactor_test.rb \
  test/unit/security/observability_span_scrubber_test.rb \
  test/unit/security/sentry_initializer_test.rb \
  test/unit/security/opentelemetry_initializer_test.rb \
  test/controllers/concerns/sign/error_responses_test.rb \
  test/services/op_browser_refresh_rotation_test.rb \
  test/controllers/op_browser_session_request_test.rb \
  test/services/oidc/token_exchange_service_test.rb \
  test/controllers/visa/oauth_token_rate_limit_test.rb \
  test/controllers/visa/oauth_refresh_after_stop_test.rb \
  test/services/oidc_refresh_token_issuer_result_test.rb \
  test/services/visa/app/oidc_authorization_result_finalizer_test.rb \
  test/resolvers/op_browser_session_resolver_test.rb \
  test/services/oidc/org_authorization_code_window_test.rb \
  --seed 38541
```

Result: **174 runs, 1,597 assertions, 0 failures, 0 errors, 0 skips**. The observability span
scrubber suite was also run while OTLP batch-exporter registration was temporarily removed, then
the registration was restored; result: 12 runs, 24 assertions, no failures or errors.

Other checks:

- Targeted RuboCop command, passed with no offenses (29 files):

  ```sh
  direnv exec . bin/rubocop \
    app/controllers/concerns/base_oauth_token_endpoint.rb \
    app/controllers/concerns/op_browser_session_request.rb \
    app/controllers/concerns/sign_error_responses.rb \
    app/operations/auth_refresh_token_issuer.rb \
    app/operations/oidc_refresh_token_issuer.rb \
    app/resolvers/op_browser_session_resolver.rb \
    app/services/oidc_authorization_code_redemption_service.rb \
    app/services/oidc_token_exchange_coordinator.rb \
    app/services/visa/app/oidc_authorization_result_finalizer.rb \
    config/initializers/lograge.rb \
    config/initializers/opentelemetry.rb \
    config/initializers/sentry.rb \
    lib/observability_redactor.rb \
    lib/observability_span_scrubber.rb \
    test/controllers/concerns/sign/error_responses_test.rb \
    test/controllers/op_browser_session_request_test.rb \
    test/controllers/visa/oauth_refresh_after_stop_test.rb \
    test/controllers/visa/oauth_token_rate_limit_test.rb \
    test/initializers/lograge_observability_test.rb \
    test/resolvers/op_browser_session_resolver_test.rb \
    test/services/oidc/token_exchange_service_test.rb \
    test/services/oidc/org_authorization_code_window_test.rb \
    test/services/op_browser_refresh_rotation_test.rb \
    test/services/oidc_refresh_token_issuer_result_test.rb \
    test/services/visa/app/oidc_authorization_result_finalizer_test.rb \
    test/unit/security/observability_redactor_test.rb \
    test/unit/security/observability_span_scrubber_test.rb \
    test/unit/security/opentelemetry_initializer_test.rb \
    test/unit/security/sentry_initializer_test.rb
  ```
- `ruby -c "$file"` was run individually for each of those 29 paths in a shell loop: passed
  (`Syntax OK` for every file).
- `git diff --check`: passed.
- `direnv exec . bundle exec brakeman --quiet --no-pager --exit-on-warn --exit-on-error`: passed,
  zero warnings and zero errors.
- `direnv exec . bin/rails zeitwerk:check`: passed (“All is good!”); Rails emitted an existing
  MessagePack early-load warning.
- YAML/key check for `config/locales/en.yml` and `config/locales/ja.yml`: both contain
  `errors.application_error`. The optional `bin/i18n-tasks health` command was unavailable because
  the binary is not installed.
- No changes under `Gemfile*`, `config/credentials/`, or database migrations/schema files.

The checks ran against the uncommitted working tree at the HEAD above. No deployment was performed.
