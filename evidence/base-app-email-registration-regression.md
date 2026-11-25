# Base App email signup regression checks

Access `c1eb708c5`, Governance `bd795652a`. Both commands used the local development checkout and
its PostgreSQL test databases. Neither working tree was clean.

## Access

```sh
direnv exec . bin/rails test test/controllers/auth/app/base_app_email_registration_{answers,passkeys}_controller_test.rb test/controllers/auth/app/base_fapi_passkeys_controller_test.rb test/services/webauthn/verifier_uv_policy_test.rb
```

14 runs, 68 assertions, zero failures, errors or skips. Coverage includes refusal without bound Auth
state, the existing sign-in passkey flow, and using the key from verified registration to verify a
later synthetic assertion.

## Governance

```sh
direnv exec . bin/rails test test/integration/base_app_email_h{1,3}_ingress_test.rb test/integration/base_app_registration_cancellation_ingress_test.rb test/operations/base_app_email_h3_{committer,concurrency}_test.rb test/operations/client_registration_{account_creator,start_committer}_test.rb test/jobs/client_registration_{expiry,purge}_job_test.rb
```

10 runs, 70 assertions, zero failures, errors or skips. Coverage includes invalid H1/H3/H5 ingress,
successful account commit with a synthetic verified message, identical retry, altered retry refusal,
cancellation after completion and cancellation winning a two-connection row-lock race.

No SES delivery or browser sign-up was performed. Browser WebAuthn, live Jump traversal, concurrent
H3 winning the lock, and Base session issuance for this signup remain unverified.
