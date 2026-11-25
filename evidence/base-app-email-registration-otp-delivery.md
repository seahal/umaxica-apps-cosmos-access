# Base App email registration OTP delivery gate

Access revision `579618c022a5e55fa1c807be5f13c4b1d2392648`. Repository inspection used
`rg -n 'Governance Email OTP delivery authority is unavailable' app` and read
`app/mailers/email/app/otp_mailer.rb`.

The App OTP mailer wraps delivery in `require_governance_delivery_authority!`. That callback
validates the shape of existing OTP bindings and then raises unconditionally. Selecting a local mail
delivery backend alone does not bypass this callback. The new email sign-up path has not been
connected to this mailer.

A test-only local mailbox would require an explicit development path with external delivery
disabled. Enabling actual email delivery requires resolving the Governance authority contract and
the outstanding delivery budget and failure-accounting decisions. No email was sent and no OTP was
recorded.

## Development SES configuration check

A development Rails runner checked that the configured SMTP username and password both resolve to
present values. It printed only a boolean result. No SMTP connection was made and no message was
sent. The existing transport configuration is available for reuse once the signup grant is
implemented.
