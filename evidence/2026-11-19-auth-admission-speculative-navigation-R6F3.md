# Auth admission and speculative navigation

Date: 2026-11-19 JST. Access base HEAD: `24c2aef23`. Tests ran with the local changes.

```sh
direnv exec . env SMTP_FROM_ADDRESS_APP_OTP=app-otp@example.com \
  SMTP_FROM_ADDRESS_ORG_OTP=org-otp@example.com bin/rails test \
  test/controllers/auth/ceremony_unavailable_test.rb \
  test/controllers/auth/org/base_fapi_admissions_controller_test.rb \
  test/controllers/visa/org/pushed_authorization_navigation_test.rb \
  test/controllers/visa/oauth_pushed_authorization_requests_controller_test.rb \
  test/controllers/visa/ceremony_unavailable_test.rb
```

33 tests, 752 assertions, zero failures, errors or skips.

- An App Auth SID without its admission cannot enter the registered App email and passkey
  ceremonies. The route tests assert refusal, no redirect or new Auth SID, no new ceremony or OTP
  transaction, and no queued delivery.
- Auth Org rejects single and combined speculative purposes with the original admission untouched.
- App Visa bootstrap, Auth admission, Auth result handoff and Visa result reject
  `Sec-Purpose: prefetch;prerender`. The same normal navigations continue to Auth, then Visa issues
  the code. The App passkey case exercises signed verification and code exchange.
- Org Visa leaves PAR unspent on a speculative request.

These are request tests. Browser and CDN Fetch Metadata behavior and real Base session establishment
are outside this run.
