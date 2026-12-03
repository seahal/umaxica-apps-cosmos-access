# Access contracts for Step-Up contact addition

Access HEAD at the start of the earlier return-path work: `5a802c056`.

Email registration accepts `flow=addition` and calls `settings_email_admission` /
`settings_email_candidate`. The signed request and response allowlists also name
`settings_telephone_admission` and `settings_telephone_candidate`.

`bin/rails test test/controllers/auth/app/verification/registration/emails_controller_test.rb`: 10
runs, 58 assertions, 0 failures.

The telephone registration controller, SMS delivery for addition, the cross-app sign-in journeys,
and full RuboCop / erb_lint / bun runs are not done. Cockpit notes are in
`umaxica-apps-cosmos-cockpit/evidence/2026-12-03-step-up-contact-addition-P3N8.md`.
