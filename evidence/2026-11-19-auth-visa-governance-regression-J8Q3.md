# Access and Governance FAPI regression run

Date: 2026-11-19 JST. Access base HEAD: `d0d2c9b5e`. Governance HEAD: `bec7f2653`. The tests were
run in the local development worktrees.

## Access

```sh
direnv exec . env SMTP_FROM_ADDRESS_APP_OTP=app-otp@example.com \
  SMTP_FROM_ADDRESS_ORG_OTP=org-otp@example.com bin/rails test \
  test/controllers/auth test/controllers/visa test/services/base_pushed_authorization_consumer_test.rb
```

144 tests, 2081 assertions, zero failures, errors or skips. The first run found stale Auth App
controller expectations and Org grant fixtures whose expiry exceeded the current Operator root
deadline. The rerun uses the real App sign-in/sign-up controller mapping and bounds the Org test
grants by their parent deadline.

## Governance

```sh
direnv exec . bin/rails test \
  test/integration/base_fapi{_browser_entry,_rate_limit}_test.rb \
  test/integration/base_app_email_h1{_ingress,_rate_limit}_test.rb \
  test/operations/base_fapi_login_{exchange_operation,finalizer,start_operation}_test.rb \
  test/operations/client_registration_start_{committer,enforcement}_test.rb
```

32 tests, 376 assertions, zero failures, errors or skips.

These runs do not establish live browser completion. The development connection checks to both
canonical private-port backchannels timed out. Org first-contact cookie confirmation, credential
verification and interactive result completion remain unverified.
