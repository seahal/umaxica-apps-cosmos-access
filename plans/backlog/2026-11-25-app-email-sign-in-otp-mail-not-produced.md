# APP Email sign-in OTP mail is never produced

Status: Structured suppression logging implemented and database-verified on 2026-12-01. The
requested regression group passed against the disposable PostgreSQL test cluster (141 runs, 3,430
assertions). This verifies the observability fix; it does not claim that every historical local
delivery failure was reproduced.

## Symptom

In local development on 2026-11-25, requesting an APP Email sign-in OTP produced no mail. The
`OtpMailDeliveryJob` runs and finishes without error, but neither file delivery
(`tmp/development-mail/`) nor SMTP receives a message. Requests were repeated several times with
the same result; the user cannot sign in by Email locally.

## Observations

- Jobs `92ae583f-…` (enqueued 08:40:13 UTC) and `28042fb8-…` both report `Performed` in about
  130–160 ms. The job log shows the ceremony session lock, the `ClientEmailCeremonyTransaction`
  lookup and lock, and a database clock read, then nothing else: no Governance
  `email_authentication_lookup` call and no mail delivery.
- At diagnosis time the locked transaction (id 4) was `pending`, purpose and operation
  `sign_in`, `otp_expires_at` in the future, `otp_consumed_at`/`otp_cancelled_at` blank, verifier
  present, and its `otp_generation` matched the generation carried in the job arguments.
- The mail is suppressed silently: `EmailSignInOtpDeliveryGuard` and
  `EmailCeremonyOtp#deliver_email_otp!` return `false` without logging, so the failure is not
  observable.

## Hypothesis (unverified)

With the deliverability conditions apparently satisfied, the remaining early return is the
verifier comparison in `app/models/concerns/email_ceremony_otp.rb` (`deliver_email_otp!`):
`email_otp_digest(code)` of the decrypted code differs from the stored `otp_verifier`. Candidate
causes to check: the digest binding inputs at issue time versus delivery time (for example
`actor_ref`, `session_ref`, or other bound attributes assigned after `issue_email_otp!`), the
`OutboundSensitivePayload` encrypt/decrypt round trip, and `APP_EMAIL_OTP_VERIFIER_KEY` parity
between web and job processes.

## Separate local-environment note

`ACCESS_DEVELOPMENT_EMAIL_FILE_DELIVERY=1` from `.envrc.local` was missing from a previously
started dev server, so an earlier OTP went to SMTP. Restarting `bin/dev` under a clean
`direnv exec .` was needed. This is independent of the defect above.

## Expected outcome

- An issued APP Email sign-in OTP is delivered when the ceremony and transaction are current.
- A suppressed delivery is observable (a structured log event without the code or address), per
  `generic/no-silent-fallback.mdc`.
- A regression test covers issue → enqueue → delivery of the sign-in OTP mail.

## Implementation

The issue-to-delivery verifier mismatch and silent suppression paths now emit safe structured
reason-code events. Regression coverage verifies delivery suppression without including the
address, code, token, or other PII.
