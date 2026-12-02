# First Email and TOTP Enrollment Cancellation

Date: 2026-12-01

## Scope

- Access HEAD `77701492ce349917d961d744925643fc428fc4b0`, with uncommitted changes:
  - `config/routes/auth.rb`: `POST /verification/registration/{email,totp}/cancellation`.
  - `app/controllers/auth/app/verification/registration/{emails,totps}_controller.rb`: `cancel`.
  - `app/views/auth/app/verification/registration/{emails/new,emails/edit,totps/new,totps/show}.html.erb`:
    shared `auth/app/sign/cancel` confirmation.
  - `test/controllers/auth/app/verification/registration/{emails,totps}_controller_test.rb`.
- Cockpit HEAD `8a04fe1b98fa7588376ee1ed85d1810938fec2fa`, with uncommitted changes:
  - `app/controllers/base/app/identity/first_enrollments/completions_controller.rb`: `error=access_denied`
    returns to `/identity`.
  - `test/controllers/base/app/first_method_enrollments_test.rb`.

## Test database recovery

Worker clones and base test databases contained committed rows left by an OOM-killed run
(`op_app_grants` and `client_token_dbsc_challenges` referencing fixture IDs no longer loaded).
Fixture loading failed with `ActiveRecord::InvalidForeignKey` in every test, including unchanged
tests. With user approval:

1. Dropped all 180 `test_*_<worker>` clones.
2. Ran the recovery sequence in `docs/operations/db-workflow.md`
   (`RAILS_ENV=test bin/rails db:drop db:create`, then migrations-only `migrate(skip_initialize: true)`).
3. Confirmed `db/*_structure.sql` checksums were unchanged.

`.envrc` exports `PARALLEL_WORKERS=12`, so a `PARALLEL_WORKERS=1` prefix before `direnv exec`
is overridden and tests still use worker clones.

## Commands and observations

- Access: `bin/rails test test/controllers/auth/app/verification/registration/ test/controllers/auth/app/settings_passkeys_controller_test.rb`
  — 29 runs, 158 assertions, 0 failures, 0 errors.
- Access: `bin/rubocop` on changed Ruby files — no offenses; `bundle exec erb_lint` on the four views — no errors.
- Cockpit: `bin/rails test test/controllers/base/app/first_method_enrollments_test.rb` — 6 runs, 0 failures;
  `bin/rubocop` on changed files — no offenses after autocorrect.

## Gaps

- No browser check of the popover confirmation on these four pages.
- The Governance-side first-method admission is not notified on cancellation; it expires on its deadline,
  matching the existing passkey cancellation.
