# Base Org pushed authorization with a bound Visa browser

Date: 2026-11-19 JST. Access base HEAD: `3cfee8a8a`. Tests ran with the local changes.

```sh
direnv exec . env SMTP_FROM_ADDRESS_APP_OTP=app-otp@example.com \
  SMTP_FROM_ADDRESS_ORG_OTP=org-otp@example.com bin/rails test \
  test/controllers/visa/org/pushed_authorization_navigation_test.rb \
  test/controllers/visa/oauth_pushed_authorization_requests_controller_test.rb \
  test/services/base_pushed_authorization_consumer_test.rb \
  test/services/visa/app/oidc_authorization_result_finalizer_test.rb \
  test/controllers/visa/ceremony_unavailable_test.rb
```

37 tests, 407 assertions, zero failures, errors or skips. With a bound Visa Org browser, the
existing authorization GET consumes PAR, opens the existing Auth Org admission, and returns the same
handoff while the original browser may still retry. A different browser is refused. Missing cookie
proof and speculative navigation leave the pushed request unspent. For `prompt=none`, the controller
tests use an installed root or no root and check the registered callback. The active passkey root
yields one realm-local code and the original authentication time. Without a root the callback has
`login_required`, state, and issuer, with no code.

App's existing cookie bootstrap and result regressions passed. Org first-contact Visa bootstrap,
credential verification in Auth Org, and the normal interactive result through the Base Org session
remain unverified here. This run added no route or schema.
