# Audit browser ceremony history guard inline script

Status: Addressed for Auth on 2026-11-25 by `specs/auth-webauthn-browser-module/spec.md`.

## Background

At audit time, `app/views/shared/_browser_ceremony_history_guard.html.erb` embedded an inline
`<script>` on 21 `app/views/auth/**` screens and on
`app/views/visa/app/sign/in/resolutions/show.html.erb`.

On `pagehide` and bfcache-restored `pageshow` (`event.persisted`), the script hides `<main>` and
sends a `HEAD` request with `X-Cosmos-Ceremony-History` to verify whether the server-side ceremony
state (`BrowserCeremonyHistoryValue`) is still valid, replacing `<main>` with a refusal message if
stale.

## Goal

Audit whether this inline script is required as a security/privacy control or can be removed or
migrated so that views minimize custom inline JavaScript (targeting HTML + CSS plus standard
Importmap / Turbo / Stimulus, with Turnstile and Passkey as exceptions).

## Audit questions

- Confirm whether `Cache-Control: no-store` and server-side ceremony/session checks are sufficient
  without the client-side bfcache `HEAD` guard, or whether bfcache restoration concealment remains a
  required security/privacy boundary (e.g. shared-device exposure after sign-out or ceremony
  completion).
- If the guard must remain, evaluate moving the inline `<script>` into a Stimulus controller loaded
  through Importmap rather than embedding an inline `<script>` in views.
- If the guard can be removed, identify all affected controller hooks
  (`BrowserCeremonyHistoryCheck`), value objects (`BrowserCeremonyHistoryValue`), helpers, partials,
  and tests (`test/controllers/auth/app/app_sign_in_history_test.rb`,
  `test/controllers/visa/app/sign/in/resolutions_controller_test.rb`, etc.).

## Outcome

Auth keeps the bfcache guard and loads it from
`app/assets/javascripts/auth/history_guard.js` through
`app/views/auth/shared/_browser_ceremony_history_guard.html.erb`. Auth responses use an external
same-origin script and retain only provider sources explicitly needed by the page. Visa continues
to render the existing shared inline partial through its own helper, outside this Auth change.

The implementation and security checks are covered by the active WebAuthn spec; final verification
is recorded there and in its evidence entry.
