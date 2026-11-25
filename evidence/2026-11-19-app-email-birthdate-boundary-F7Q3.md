# App email sign-up birthdate boundary

Date: 2026-11-19 JST

- Access base HEAD: `92a286f2e9642b1160579e77d673c21d1752f2bb`.
- Governance base HEAD: `4c9d10d2681405a6ed781387f0da35713f7938c0`.
- Commands ran in the local development worktrees with the added regression tests.

## Commands and results

Access (26 tests, 98 assertions, zero failures, errors or skips):

```sh
direnv exec . env SMTP_FROM_ADDRESS_APP_OTP=app-otp@example.com \
  SMTP_FROM_ADDRESS_ORG_OTP=org-otp@example.com bin/rails test \
  test/controllers/auth/app/base_app_email_registration_birthdate{,_boundary}_test.rb \
  test/services/{age_eligibility,sign_up_eligibility_policy}_test.rb
```

Governance (43 tests, 194 assertions, zero failures, errors or skips):

```sh
direnv exec . bin/rails test \
  test/policies/client_registration_eligibility_policy_test.rb \
  test/models/concerns/has_birthdate_test.rb test/services/age_eligibility_test.rb \
  test/integration/base_app_email_h1_ingress_test.rb
```

On 2024-03-01, Access passes February 29 to H1 and advances to `awaiting_h2`; on today's date,
tomorrow's date, missing input or malformed text it returns 400, preserves `email_verified` and does
not issue H1. The existing controller test separately checks signing and encryption of the H1
envelope. Governance's registration policy agrees at the same inputs. Governance's `HasBirthdate`
age helpers were exercised independently; the email registration policy does not use them. Local
Rails and Edge searches found no live 13- or 16-year registration threshold or legacy `.com`
authentication-age screen.

The older pre-split policy and credential-abuse documentation describe accepting dates such as
`2000-02-31`, which the current App email handoff rejects during ISO calendar parsing. The date
policy and implementation were left as found pending clarification. This run did not exercise real
browser completion, production deployment, or registration through another method.
