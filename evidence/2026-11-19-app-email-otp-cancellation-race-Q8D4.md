# App email OTP resend and cancellation

Access HEAD `f9e3faa653e2172e4e59da23a55b33b6907daec5` plus the new concurrency tests.

```sh
direnv exec . env SMTP_FROM_ADDRESS_APP_OTP=app-otp@example.com \
  SMTP_FROM_ADDRESS_ORG_OTP=org-otp@example.com bin/rails test \
  test/concurrency/base_app_email_registration_otp_race_test.rb \
  test/operations/base_app_email_registration_otp_test.rb \
  test/operations/email_sign_up_otp_delivery_guard_test.rb
```

6 tests and 43 assertions passed with zero failures, errors or skips. Each race used two PostgreSQL
connections and waited for PostgreSQL to report that the second operation was blocked.

- Cancellation committed first. The waiting resend was refused, the OTP generation stayed the same,
  and the queued job did not deliver.
- Resend committed first. The generation changed, cancellation then committed, and neither queued
  generation delivered when the jobs ran after cancellation.

This exercised the production operations with Rails test delivery. External SES delivery and a
browser round trip across the development services were outside this test.
