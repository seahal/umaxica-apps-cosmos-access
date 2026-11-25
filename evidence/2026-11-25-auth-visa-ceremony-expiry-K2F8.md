# Auth and Visa browser ceremony deadline verification

HEAD: `a78de49b62ce2327765fdacb59208c3efc4cbee7`. Checks ran against the
uncommitted implementation and the existing dirty worktree. Results are not a clean HEAD baseline.

- 32 Rails tests, 438 assertions passed, including switch and lock-across-deadline coverage.
- 14 Rails tests, 72 assertions passed for Secrets, Passkey, result acceptance, and the deadline value.
- Visa resolution refusal passed (1 test, 2 assertions). The controller test injects the expiry denial
  and checks that no form or preview is reached. Owning-clock behavior is tested separately.
- Isolated Chromium: 1 passed. The next GET for an already-open Auth APP form received a 410
  without a form after the test database deadline.
- Focused RuboCop: 18 files passed.
- Brakeman wrapper failed during its latest-version lookup. The bundled scanner ran with the same
  scan flags and reported zero errors and warnings.
- Bun checks passed format, lint and type checks, and stopped at Knip's unused `expect` export
  in `e2e/rails/fixtures.ts`. Later Bun stages did not run.
- The broader Visa resolution run reported a form-count assertion and a missing session in
  the DBSC registration test. Baseline attribution was not independently established.

## Commands

```sh
git rev-parse HEAD
direnv exec . bin/rails test test/controllers/auth/app/sign/toggles_controller_test.rb test/services/auth_admission_binding_concurrency_test.rb test/operations/base_app_email_sign_in_otp_test.rb test/operations/base_app_email_registration_otp_test.rb test/concurrency/base_app_email_registration_otp_race_test.rb test/controllers/auth/org/base_fapi_admissions_controller_test.rb test/controllers/auth/app/base_app_email_sign_ins_controller_test.rb test/controllers/auth/app/base_app_telephone_registrations_controller_test.rb test/controllers/auth/app/base_app_telephone_registration_birthdates_controller_test.rb
direnv exec . bin/rails test test/controllers/auth/app/base_fapi_passkeys_controller_test.rb test/controllers/auth/app/sign/in/secrets_controller_test.rb test/controllers/visa/app/sign/in/resolutions_controller_test.rb test/services/base_result_acceptance_curfew_test.rb test/values/admission_curfew_value_test.rb
direnv exec . bin/rails test test/controllers/auth/app/sign/in/secrets_controller_test.rb test/controllers/auth/app/base_fapi_passkeys_controller_test.rb test/services/base_result_acceptance_curfew_test.rb test/values/admission_curfew_value_test.rb
direnv exec . bin/rails test test/controllers/visa/app/sign/in/resolutions_controller_test.rb --include /expired_resolution/
direnv exec . bun run test:e2e:rails e2e/rails/auth-phase-history.spec.ts -g 'already-open'
direnv exec . bin/rubocop app/controllers/concerns/{auth_admission_curfew_gate,app_sign_in_ended_response,base_fapi_auth_admission,base_app_email_registration_session}.rb app/controllers/auth/app/sign/oidc_handoffs_controller.rb app/controllers/auth/app/sign/in/{secrets_controller,passkeys_controller,passkey/options_controller,passkey/verifications_controller}.rb app/controllers/visa/app/oidc/toggles_controller.rb app/services/base_auth_admission_coordinator.rb app/operations/base_app_{email_sign_in,email_registration,telephone_registration}_otp.rb test/controllers/auth/app/sign/{toggles_controller_test,in/secrets_controller_test}.rb test/services/auth_admission_binding_concurrency_test.rb test/support/auth_admission_test_factory.rb
direnv exec . bin/brakeman --quiet --no-pager --exit-on-warn --exit-on-error
direnv exec . bundle exec brakeman --quiet --no-pager --exit-on-warn --exit-on-error
direnv exec . bun run check
```

## Follow-up

The Visa suite passed all 9 tests and 42 assertions after aligning the test with the
cancel form's DELETE override and initializing the DBSC test request and session-choice fixture.
The Bun gate passed after removing its unused fixture export.

```sh
direnv exec . bin/rails test test/controllers/visa/app/sign/in/resolutions_controller_test.rb
direnv exec . bun run check
```

The combined regression rerun passed 64 tests and 661 assertions (seed 39799).
An earlier combined run reported one error (seed 57064); its exact error was
not retained in the captured output. The final focused Chromium run, targeted
RuboCop, and bundled Brakeman scan also passed.

```sh
direnv exec . bin/rails test test/controllers/auth/app/sign/toggles_controller_test.rb test/services/auth_admission_binding_concurrency_test.rb test/operations/base_app_email_sign_in_otp_test.rb test/operations/base_app_email_registration_otp_test.rb test/concurrency/base_app_email_registration_otp_race_test.rb test/controllers/auth/org/base_fapi_admissions_controller_test.rb test/controllers/auth/app/base_app_email_sign_ins_controller_test.rb test/controllers/auth/app/base_app_telephone_registrations_controller_test.rb test/controllers/auth/app/base_app_telephone_registration_birthdates_controller_test.rb test/controllers/auth/app/base_fapi_passkeys_controller_test.rb test/controllers/auth/app/sign/in/secrets_controller_test.rb test/controllers/visa/app/sign/in/resolutions_controller_test.rb test/services/base_result_acceptance_curfew_test.rb test/values/admission_curfew_value_test.rb test/controllers/auth/app/base_app_email_registration_answers_controller_test.rb test/controllers/auth/app/base_app_email_registration_passkeys_controller_test.rb test/controllers/auth/app/base_app_email_registrations_controller_test.rb test/controllers/auth/app/base_app_google_registration_steps_controller_test.rb test/controllers/auth/app/base_app_telephone_registration_passkeys_controller_test.rb
direnv exec . bin/rubocop app/operations/base_app_{email_registration,email_sign_in}_otp.rb test/controllers/auth/app/base_app_{email_registrations,email_registration_answers,telephone_registration_passkeys}_controller_test.rb test/controllers/visa/app/sign/in/resolutions_controller_test.rb
```

The switch request suite passed 9 tests and 191 assertions (seed 23751). The added
case prepares a switch via Auth, then presents the original deadline to the
binding clock during the Visa request. Visa responds 400 with no redirect or
successor. The original binding remains redeemed and its ceremony admitted.
RuboCop passed for the updated test.

```sh
direnv exec . bin/rails test test/controllers/auth/app/sign/toggles_controller_test.rb
direnv exec . bin/rubocop test/controllers/auth/app/sign/toggles_controller_test.rb
```

A follow-up combined regression rerun with `--seed 57064` passed 68 runs and 710 assertions
(0 failures, 0 errors, 0 skips).

```sh
direnv exec . bin/rails test --seed 57064 test/controllers/auth/app/sign/toggles_controller_test.rb test/services/auth_admission_binding_concurrency_test.rb test/operations/base_app_email_sign_in_otp_test.rb test/operations/base_app_email_registration_otp_test.rb test/concurrency/base_app_email_registration_otp_race_test.rb test/controllers/auth/org/base_fapi_admissions_controller_test.rb test/controllers/auth/app/base_app_email_sign_ins_controller_test.rb test/controllers/auth/app/base_app_telephone_registrations_controller_test.rb test/controllers/auth/app/base_app_telephone_registration_birthdates_controller_test.rb test/controllers/auth/app/base_fapi_passkeys_controller_test.rb test/controllers/auth/app/sign/in/secrets_controller_test.rb test/controllers/visa/app/sign/in/resolutions_controller_test.rb test/services/base_result_acceptance_curfew_test.rb test/values/admission_curfew_value_test.rb test/controllers/auth/app/base_app_email_registration_answers_controller_test.rb test/controllers/auth/app/base_app_email_registration_passkeys_controller_test.rb test/controllers/auth/app/base_app_email_registrations_controller_test.rb test/controllers/auth/app/base_app_google_registration_steps_controller_test.rb test/controllers/auth/app/base_app_telephone_registration_passkeys_controller_test.rb
```

## Final verification addendum (2026-11-25)

Final checks ran against HEAD `a78de49b62ce2327765fdacb59208c3efc4cbee7` plus the shared,
uncommitted worktree. `git status --short --untracked-files=normal` reported 1,173 entries; results
are not a clean-HEAD baseline.

- Whitespace checks passed for task-owned tracked changes and all 14 new task files. Repository-wide
  `git diff --check` reports one extra blank line at EOF in unrelated
  `adr/cosmos-identity-without-inertia.md:137`.

- Focused Auth APP/ORG, Google callback, cancellation, and Visa tests passed: 33 runs, 312
  assertions, 0 failures/errors.
- Isolated Chromium system test passed: 1 run, 21 assertions. The browser opens a real APP
  passkey form through a synthetic local Base FAPI handoff, advances the admission and ceremony
  expiry from the owning database clock, then verifies that the form's next challenge POST receives
  localized HTTP 410 with private/no-store, no-referrer, and `script-src 'none'`; no challenge ID
  or authentication evidence is produced.
- Focused RuboCop passed for all 13 changed Ruby files. ERB lint passed for all 1,017 files.
- Bundled Brakeman scan passed with 0 warnings and 0 errors. The repository `bin/brakeman` wrapper
  still fails before scanning because its forced latest-version lookup returns no gem specification;
  invoking the locked bundled scanner directly avoids that lookup.
- The focused static invariant set ran 26 tests / 144 assertions with one failure in
  `SignEntryClassificationGuardTest#test_every_reachable_Auth_route_resolves_to_a_declared_classification`.
  It reports missing classifications across the Auth route set. The deadline change does not
  alter that classification system, so the wider route cleanup remains outside this scope.

```sh
direnv exec . bin/rails test test/lib/base_app_google_registration_oauth_test.rb test/controllers/auth/app/sign_cancellations_controller_test.rb test/controllers/auth/org/sign/in/passkeys_controller_test.rb test/controllers/auth/org/base_fapi_admissions_controller_test.rb test/controllers/visa/app/sign/in/resolutions_controller_test.rb
direnv exec . bash -c 'export PARALLEL_WORKERS=1 PLAYWRIGHT_CLI_EXECUTABLE_PATH=./node_modules/.bin/playwright PLAYWRIGHT_CHROMIUM_EXECUTABLE=/usr/bin/chromium-browser RUBY_DEBUG_ENABLE=0; exec bin/rails test test/system/auth/ceremony_deadline_test.rb'
direnv exec . bin/rubocop app/services/base_app_google_registration_admission.rb lib/base_app_google_registration_oauth.rb app/controllers/auth/app/sign/cancellations_controller.rb app/controllers/concerns/base_admission_browser_binding.rb app/controllers/auth/org/sign/oidc_handoffs_controller.rb app/controllers/auth/org/sign/in/passkeys_controller.rb app/controllers/auth/org/sign/in/passkey/options_controller.rb test/lib/base_app_google_registration_oauth_test.rb test/controllers/auth/app/sign_cancellations_controller_test.rb test/controllers/auth/org/sign/in/passkeys_controller_test.rb test/controllers/auth/org/base_fapi_admissions_controller_test.rb test/controllers/visa/app/sign/in/resolutions_controller_test.rb test/system/auth/ceremony_deadline_test.rb
direnv exec . bundle exec erb_lint --lint-all
direnv exec . bundle exec brakeman --quiet --no-pager --exit-on-warn --exit-on-error
direnv exec . bin/rails test test/security/invariants/lifecycle_direct_state_write_invariant_test.rb test/security/invariants/controller_lifecycle_order_invariant_test.rb test/unit/security/app_test_bypass_guard_test.rb test/unit/security/sign_entry_classification_guard_test.rb test/values/admission_curfew_value_test.rb test/services/base_result_acceptance_curfew_test.rb test/services/auth_admission_binding_concurrency_test.rb
```
