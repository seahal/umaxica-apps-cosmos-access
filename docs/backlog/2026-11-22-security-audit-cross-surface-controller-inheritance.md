# Cross-surface controller inheritance (`Auth::Org` subclassing `Auth::App`)

Status: open (Medium finding from 2026-11-22 security audit).
Baseline: `eda79a9a2e3899f47aab3b547fb4e4d00a38e496` plus working tree.

## Affected locations

- `app/controllers/auth/org/sign/in/passkeys_controller.rb:7` (`< Auth::App::Sign::In::PasskeysController`)
- `app/controllers/auth/org/sign/in/passkey/verifications_controller.rb:8` (`< Auth::App::Sign::In::Passkey::VerificationsController`)
- `app/controllers/auth/org/sign/in/passkey/options_controller.rb:8` (`< Auth::App::Sign::In::Passkey::OptionsController`)
- `app/controllers/auth/org/sign/oidc_handoffs_controller.rb:7` (`< ::Auth::App::Sign::OidcHandoffsController`)
- `app/controllers/auth/app/sign/in/passkeys_controller.rb:27`, `51`, `70`, `185`

## Observation

Four staff-surface (`Auth::Org`) authentication controllers inherit directly from customer-surface
(`Auth::App`) controllers rather than sharing a realm-neutral concern. `Auth::App::Sign::In::PasskeysController`
branches by inspecting `controller_path` (`controller_path.start_with?("auth/org/") ? :org : :app`,
line 70). As a result:

- Staff passkey actions share `auth_app_default_web` / `auth_app_sign_in` rate-limit scope names
  (with `"org:"` key prefixes).
- `Auth::Org::Sign::In::PasskeysController#new` renders `auth/app/sign/in/passkeys/new` (line 51)
  and customer-surface error copy `t("sign.app.authentication.operation_unavailable")` (line 185).

## Risk

This violates surface isolation (`AGENTS.md` and `.agents/harnesses/rules/project/surfaces.mdc`).
Any future callback change, relaxation, or helper added to `Auth::App::Sign::In::PasskeysController`
or `Auth::App::Sign::OidcHandoffsController` silently propagates to the staff (`Auth::Org`)
authentication boundary.

## Recommended remediation

Extract shared passkey sign-in and OIDC handoff logic into explicit, realm-neutral concerns, and
have `Auth::App::*` and `Auth::Org::*` controllers inherit independently from `::ApplicationController`
(or dedicated surface base controllers) with explicit realm constants, views, rate-limit scopes, and
translations.
