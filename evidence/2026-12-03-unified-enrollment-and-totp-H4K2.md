# Access return URLs for unified enrollment

HEAD at start of this note: Access `5a802c056`. Return-path edits are uncommitted.

Email and TOTP registration ceremonies now send the browser to
`/identity/email/enrollment/completion` and `/identity/totp/enrollment/completion` on Base.

## Command

`bin/rails test test/controllers/auth/app/verification/registration/totps_controller_test.rb test/controllers/auth/app/verification/registration/emails_controller_test.rb`

20 runs, 136 assertions, 0 failures.

Full `bin/rubocop`, `erb_lint` and `bun` were not run in this pass. Cockpit coverage is in
`umaxica-apps-cosmos-cockpit/evidence/2026-12-03-unified-enrollment-and-totp-H4K2.md`.
