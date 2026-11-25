# Step-up verification screens ticket

This ticket covers the App step-up screens served on `auth.umaxica.app/verification` and the passkey
registration screen at `/verification/registration/passkey/new`. It records the baseline left by the
2026-11-24 working session and the implementation outcome below. Org step-up shares the same
template and is included where noted.

## Baseline state (uncommitted when written)

- `app/views/auth/shared/step_up_passkey.html.erb` now follows the sign-in passkey flow: the
  browser checks the passkey, keeps the assertion in the form on the same screen and enables a
  visible submit button. It no longer auto-submits with `requestSubmit()`. Copy uses
  `sign.step_up_passkey.verified` and `sign.step_up_passkey.submit` in `ja.yml` and `en.yml`.
- `POST /verification/registration/passkey/cancellation` routes to
  `Auth::App::SettingsPasskeysController#cancel`. The registration screen renders the shared
  `auth/app/sign/cancel` popover against it. The action is a placeholder: it always responds
  `501 Not Implemented` with `sign.app.authentication.operation_unavailable`, because the
  cancellation outcome is undecided. `test/controllers/auth/app/settings_passkeys_controller_test.rb`
  asserts that placeholder.
- The existing test "settings registration verifies UV and returns the Governance completion
  reference" in the same file errors with `ActionView::MissingTemplate` for
  `auth/app/settings_passkeys/new` in JSON format. The session did not change that path and did not
  confirm whether the error predates it.

## Task 1: registration cancellation

Replace the placeholder `cancel` with a real cancellation.

- Owner decision on 2026-11-24: Option A returns an error to the relying party, matching step-up
  cancellation through `BaseStepUpCancellation`
  (`app/controllers/concerns/base_step_up_passkey.rb#redirect_step_up_error`).
- Discard the browser enrollment binding (`SESSION_KEY`) and the live
  `ClientSettingsPasskeyEnrollment` and any `ClientSettingsPasskeyCandidate`, through their existing
  lifecycle writers. Record the cancellation as an audit record if enrollment outcomes are audited.
- Respond with `303 See Other`. A missing or expired enrollment refuses explicitly, as
  `load_enrollment` does today.
- Replace the placeholder test with tests for success, a missing enrollment, an expired enrollment
  and a repeated cancellation.
- Load: `generic/rails-change-discipline.mdc`, `generic/routing.mdc`, `project/surfaces.mdc`,
  `generic/authentication-boundaries.mdc`, `generic/lifecycle-transition-writers.mdc`,
  `generic/no-silent-fallback.mdc`, `generic/testing.mdc`, and the relevant `docs/mermaid/`
  inventory entry.

## Task 2: step-up screen design

`/verification`, `/verification/totp` and `/verification/email` render standalone HTML with
`layout: false` and reuse `auth/app/sign/_method_choice_style`, which styles sign-in method choice,
not forms.

- Explain why verification is needed before continuing the requested operation.
- Present passkey, TOTP and email OTP as equal choices according to
  `@step_up_ceremony.allowed_methods_array`, instead of muted links under the passkey button.
- Style the `<select>` and one-time-code inputs of `step_up_email.html.erb` and
  `step_up_totp.html.erb`.
- Stop applying App-only `auth-app-*` presentation to the Org realm, or document the shared
  presentation as intended.
- Load: `DESIGN.md`, `docs/architecture/i18n.md`, `adr/i18n-explicit-translation-keys.md`.

## Task 3: move passkey ceremony scripts to Stimulus

The step-up, sign-in and registration passkey screens run WebAuthn through inline `<script nonce>`
blocks. AGENTS.md requires Stimulus for browser-API ceremonies on Importmap and Propshaft. Move them
into a shared Stimulus controller, without changing request order, CSRF handling or the
confirm-then-submit flow. The sign-in screen also hard-codes Japanese status copy; move it to
translation keys in the same change.

## Out of scope

The CSP reports for `/cdn-cgi/zaraz/s.js` come from Cloudflare Zaraz injection and are unrelated to
these screens.

## Verification

```bash
bin/rails test test/controllers/auth/step_up_passkeys_test.rb test/controllers/auth/app/settings_passkeys_controller_test.rb
bin/rubocop
bundle exec erb_lint --lint-all
```

Exercise each screen in a browser with a real authenticator. Controller tests do not cover the
WebAuthn ceremony.

## Implementation record (2026-11-24)

- Registration cancellation now locks and rechecks enrollment expiry, destroys the enrollment and
  its candidate through the enrollment association, clears the browser session binding, then
  responds with `303 See Other` to the configured Base App completion URI with
  `error=access_denied`. Missing, expired and repeated requests refuse explicitly. The Access
  staging records are not part of the credential lifecycle audit; Base records the audit fact when
  the credential mutation commits, so cancellation writes no credential-lifecycle audit event.
- The step-up screen explains the verification requirement and displays the allowed passkey, TOTP
  and email OTP methods with equal method-choice styling. App can render TOTP/email-only ceremonies;
  Org continues to expose only its allowed passkey method. TOTP/email forms use the shared
  form-control rules in `auth/app/sign/_method_choice_style`. `DESIGN.md` records that the
  `auth-app-*` prefix names shared App/Org presentation.
- Passkey assertion and attestation ceremonies now use the shared
  `app/javascript/controllers/passkey_controller.js`. The options POST still precedes the browser
  WebAuthn call, its CSRF header is retained, and verified credentials stay in the form until the
  user submits. Registration continuation retains its JSON POST and navigation. Sign-in status and
  submit copy now use explicit English and Japanese translation keys.
- The dedicated cancellation route exception is recorded in the Rails routing policy; the staging
  lifecycle note and authentication checklist are updated.

### Verification record

- Repository HEAD was `6cf35a3b94c8090c8e4fe6d7996fdff609109315`; the worktree contained uncommitted
  changes, including unrelated files. Static checks saw that worktree; Rails tests failed before
  executing application behavior.
- `bin/rails test test/controllers/auth/step_up_passkeys_test.rb test/controllers/auth/app/settings_passkeys_controller_test.rb`
  did not load the application: `PUBLIC_AUTH_SERVICE_URL` is unset in the command environment. No
  controller tests ran.
- Targeted `bin/rubocop` for the changed Ruby controllers, models and tests passed. Full `bin/rubocop`
  reports 170 offenses elsewhere in the 2,162-file repository scan.
- `bundle exec erb_lint --lint-all` passed. `bun run lint`, formatting and both TypeScript checks
  passed. `bun run check` stopped at the existing unused export `e2e/rails/fixtures.ts:60` in
  `knip`; its OpenAPI steps did not run.
- Browser and real-authenticator verification remains unverified. The browser access host was
  unavailable, and the repository's Rails browser E2E procedure covers only the public Auth landing,
  not authenticated WebAuthn ceremonies.
