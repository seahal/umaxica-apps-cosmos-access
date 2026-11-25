# Base App email registration completion

Access HEAD `da9d9778bf1e16358b03949f270f78acc302839b` plus the email registration code changes.
Governance HEAD `dbe8827e8a42508abc215b4f4ad0d4ae723a72cc`.

- Access verified the signed H2 against the expected issuer, audience and admitted browser ceremony.
  The accepted response cleared registration state and returned 303 to ordinary sign-in without
  recording authentication evidence. Replayed H2, a foreign ceremony, an added authentication epoch
  and the legacy credential response were refused. The historical birthdate route refused retired
  email passkey enrollment. OTP tests exercised resend and the superseded delivery generation.
- Governance tested account creation at H1, repeated H1 from the bound browser, registration
  enforcement, the retired email H3 receiver, and unchanged telephone credential requirements.

```sh
direnv exec . bin/rails test test/controllers/auth/app/base_app_email_registration_*test.rb \
  test/controllers/auth/app/base_fapi_passkeys_controller_test.rb \
  test/operations/base_app_email_registration_otp_test.rb

direnv exec . bin/rails test test/integration/base_app_email_h3_ingress_test.rb \
  test/integration/base_app_email_h1_ingress_test.rb \
  test/operations/client_registration_start_committer_test.rb \
  test/operations/client_registration_start_enforcement_test.rb \
  test/operations/client_registration_account_creator_test.rb
```

Access passed 13 tests and 83 assertions. Governance passed 9 tests and 110 assertions. Both had
zero failures, errors or skips. The completed H1-to-H2 round trip remains unverified in a browser:
the earlier run reached Governance and its Auth JWKS retrieval failed before H1 could commit.

The same Access command was rerun at HEAD `f633c5bac` with the OTP safety changes. It passed 14
tests and 88 assertions, with zero failures, errors or skips. A simulated unavailable destination
counter returned 503 without enqueuing delivery. An ended ceremony refused resend, and the mailer
suppressed an already queued delivery after cancellation. This exercised ordering in the local
tests; it did not exercise concurrent browser requests or actual SES delivery.
