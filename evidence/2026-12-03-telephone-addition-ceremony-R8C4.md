# Telephone addition ceremony

Access HEAD when this follow-up started: `5a802c056`. Changes are uncommitted.

## Change

`Auth::App::Verification::Registration::TelephonesController` accepts only `flow=addition`. It
admits with `settings_telephone_admission`, sends the SMS OTP through `OtpTelephoneAdapter`,
verifies the code with the existing telephone ceremony budget, and submits
`settings_telephone_candidate`. Success and cancellation redirect with 303 to
`/identity/telephone/enrollment/completion`. `SmsDeliveryJob` now delivers a registration OTP only
when `FirstTelephoneEnrollmentChallenge` accepts the binding.

## Commands

- `bin/rails test test/controllers/auth/app/verification/registration/telephones_controller_test.rb`
  — 3 runs, 0 failures.
- `bin/rubocop` on the new controller, challenge, SMS job and test — no offenses.
- `bundle exec erb_lint app/views/auth/app/verification/registration/telephones` — no errors.

The browser social-signup and identifier-first passkey sign-in journeys live on the Cockpit
enrollment tests recorded in
`umaxica-apps-cosmos-cockpit/evidence/2026-12-03-telephone-addition-ceremony-R8C4.md`.
