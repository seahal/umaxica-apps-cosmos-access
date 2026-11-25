# App passkey sign-in popup does not appear when identifier is blank

Status: Pending. Deferred on 2026-11-25 to check reproduction after recent changes. No code
changes made.

## Observed

- At the end of `log/development.access.jsonl`, `POST /sign/in/passkey/options` returned
  `422 Unprocessable Content` three times in a row (and earlier at lines 12490 and 12504).
- In `log/development.log`, SQL queries for those requests passed `find_admission_binding!`,
  `with_live_authentication_admission!`, and `usable_passkey_admission?`, then returned `422`
  before `issue_challenge!` executed.

## Cause

- `Auth::App::Sign::In::Passkey::OptionsController#create`
  (`app/controllers/auth/app/sign/in/passkey/options_controller.rb`) rejects a blank
  `params[:identifier]` with HTTP 422 and i18n key
  `sign.app.authentication.passkey.new.identifier_required`.
- `app/javascript/controllers/passkey_controller.js` handles `422` when `hasIdentifierTarget` is
  true by writing `payload.error` to `#passkey-status` and returning early before calling
  `navigator.credentials.get({ publicKey })`, so the browser passkey prompt never opens.
- Contract mismatch: `OptionsController#create` only checks `identifier` for presence and does not
  pass it to `issue_challenge!(admission)`. `PasskeysController#issue_challenge!`
  (`app/controllers/auth/app/sign/in/passkeys_controller.rb`) issues discoverable-credential
  options with `allow_ids: []`.

## Related

- Separate verification failure after a 200 options response is tracked in
  `docs/backlog/2026-11-25-app-passkey-sign-in-verification-400.md`.

## Next steps

- Reproduce on the current branch to confirm whether this is a regression from recent passkey
  sign-in changes.
- Decide whether app passkey sign-in should be pure discoverable (remove the `identifier` input
  and 422 check so the passkey prompt opens immediately) or retain an identifier requirement with
  aligned backend usage and UI feedback.

## Context

- Local checkout at diagnosis: `a78de49b62ce2327765fdacb59208c3efc4cbee7` with uncommitted
  working-tree changes.
