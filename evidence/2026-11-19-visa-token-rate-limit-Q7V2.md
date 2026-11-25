# Visa token exchange while the IP counter is unavailable

Date: 2026-11-19 JST. Access base HEAD: `0de1d7133`. Tests ran with the local changes.

```sh
direnv exec . env SMTP_FROM_ADDRESS_APP_OTP=app-otp@example.com \
  SMTP_FROM_ADDRESS_ORG_OTP=org-otp@example.com bin/rails test \
  test/controllers/visa/oauth_token_rate_limit_test.rb \
  test/controllers/visa/oauth_pushed_authorization_requests_controller_test.rb \
  test/services/oidc_token_exchange_boundary_test.rb \
  test/services/oidc/token_exchange_service_test.rb \
  test/controllers/auth/app/base_app_email_registrations_controller_test.rb
```

60 tests, 505 assertions, zero failures, errors or skips.

App and Org token requests return a non-cacheable 503 JSON OAuth error if the existing IP counter
returns no usable count or Valkey reports an outage. The controller does not call exchange, so it
does not consume a code, issue tokens, create a session or emit a DPoP nonce. With a healthy counter
that exceeds the existing threshold the response remains 429 with Retry-After 60. The App signed
PAR, passkey and DPoP exchange regression and Org code exchange boundary tests pass. The failure
cases use a local counter substitution and do not simulate a deployed Valkey failover or
real-browser Base session finalization.
