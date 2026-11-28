# OTP mail job stores the destination address in plaintext

Status: active Response: accept Risk Owner: the repository owner (GitHub `seahal`), who accepted the
exposure on 2026-11-29. Acceptance authority: the repository owner, in a working session on
2026-11-29.

## Scenario and basis

`BaseAppEmailSignInOtpOperation#enqueue` (and the other Email OTP senders) enqueue
`OtpMailDeliveryJob` through `Email::App::OtpMailer.with(email_address: ...).create.deliver_later`.
Active Job serializes the mailer params into the `solid_queue_jobs.arguments` column. The OTP code
is encrypted with `OutboundSensitivePayload.encrypt_email_otp`, but the destination `email_address`
is stored as plaintext JSON.

Observed on 2026-11-29 in development: the job row for a sign-in attempt held the address in
plaintext, and `log/development.log` repeated it because development logs the SQL `INSERT` for the
job. `OtpMailDeliveryJob.log_arguments = false` keeps the address out of the Active Job enqueue and
perform log lines; it does not affect the SQL statement or the stored row.

The exposure applies to every address submitted to an Email OTP ceremony, including unregistered
addresses whose delivery the guard later suppresses.

## Assessment and response

- Likelihood: not assessed. Exposure requires read access to the queue database, its backups or a
  log sink that records SQL statements.
- Impact: disclosure of email addresses submitted to sign-in or sign-up, including addresses that
  are not registered. No OTP code or credential is disclosed.
- Existing measures: OTP code encryption in the job payload; `log_arguments = false` on the OTP
  delivery jobs; database access controls. Not verified here: whether production log levels omit SQL
  statements, and how long finished job rows are retained.
- Residual risk: plaintext addresses remain in queue rows until Solid Queue clears finished jobs,
  and in development SQL logs.
- Acceptance rationale: the repository owner accepted the exposure rather than encrypting the
  address in the job payload at this time.
- Review triggers: a change to job payload encryption, queue retention or production log levels;
  storing queue rows or SQL logs in a shared or third-party system; an incident involving queue
  data.
- Review date: not assigned.
