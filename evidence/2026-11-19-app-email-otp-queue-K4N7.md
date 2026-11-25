# App email registration when the OTP queue refuses work

Date: 2026-11-19 JST. Access base HEAD: `8cbb3033c`. The tests ran with the queue handling changes
in the local worktree. No external mail was sent.

```sh
direnv exec . env SMTP_FROM_ADDRESS_APP_OTP=app-otp@example.com \
  SMTP_FROM_ADDRESS_ORG_OTP=org-otp@example.com bin/rails test \
  test/controllers/auth/app/base_app_email_registrations_controller_test.rb \
  test/operations/{base_app_email_registration_otp,email_sign_up_otp_delivery_guard}_test.rb \
  test/concurrency/base_app_email_registration_otp_race_test.rb \
  test/mailers/email/{surface_mailers,otp_verification_token_storage}_test.rb
```

20 tests, 167 assertions, zero failures, errors or skips. Both false enqueue results and raised
queue errors return 503 without advancing the session to OTP entry. The registration event contains
only the reason code and enqueue instrumentation receives a generic message. The issued generation
and cooldown are retained so an uncertain enqueue cannot give a retry an immediate extra send.
Controller and operation tests cover accepted delivery, refused destination counters, resend and
stale delivery rejection. The real PostgreSQL concurrency tests cover resend against cancellation.
Browser completion and real SES delivery remain unverified.
