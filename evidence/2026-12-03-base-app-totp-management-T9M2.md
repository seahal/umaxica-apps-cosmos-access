# Base App TOTP management — Access ceremony

HEAD: `5a802c056e06a4abb0482b0879d42751852cd1d0`

Uncommitted files for this change:

- `app/controllers/auth/app/verification/registration/totps_controller.rb`
- `app/models/client_first_totp_enrollment.rb`
- `app/services/client_auth_api_client.rb`
- `app/values/client_auth_api_request_jwt.rb`
- `app/adapters/client_auth_api_response_verifier.rb`
- `test/controllers/auth/app/verification/registration/totps_controller_test.rb`
- `docs/security/step-up-operation-inventory.md`

The working tree also contains the earlier FAPI query-copy edits. Those are not part of this
ceremony change.

## Behavior

Access still owns the TOTP seed and the 6-digit check. A first-method start uses
`first_method_admission` and `first_totp_candidate`. An additional start (`flow=addition`) uses
`settings_totp_admission` and `settings_totp_candidate`. A later start of an attempt that is already
verified, submitted, or locked is refused before another admission call. The same browser page can
still retry the original completion. `Referrer-Policy` stays `same-origin`.

## Commands

Re-run on 2026-12-03 after the ceremony was already present in the working tree. HEAD remained
`5a802c056e06a4abb0482b0879d42751852cd1d0`.

- `bin/rails test test/controllers/auth/app/verification/registration/totps_controller_test.rb test/models/client_first_totp_enrollment_test.rb`
  — 13 runs, 100 assertions, 0 failures.
- `bin/rubocop` on the Ruby files listed above — no offenses. `rubydex` is not installed, so
  project-index analyses were skipped.
- `bundle exec erb_lint --lint-all` — no ERB errors (1029 files). Parser warned that it loads the
  Ruby 3.3 grammar under Ruby 4.0.10.
- `bun run test:unit` — 9 files, 70 tests, passed. `bun run test` is the Playwright Rails suite and
  was not run.
- `bun run check` — format passed. Lint failed in `scripts/registration-e2e/` (curly braces,
  console, and unsafe types). Those scripts are outside this change.

Cockpit, under direnv,
`bin/rails test test/operations/rp_first_method_enrollment_test.rb test/operations/base_app_totp_removal_test.rb test/models/client_totp_credential_enrollment_concurrency_test.rb`
— 19 runs, 93 assertions, 0 failures.

## Gap

Governance commit, slot limits, and removal live in Cockpit. See that repository's evidence file
with the same name.
