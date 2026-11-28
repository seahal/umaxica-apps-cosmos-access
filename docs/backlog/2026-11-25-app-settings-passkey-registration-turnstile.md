# Decide Turnstile for APP settings passkey registration

Status: Open. Recorded on 2026-11-25 at the owner's request. The owner does not consider this a
current problem but wants it kept for review. No code was changed.

## Observed

`POST /verification/registration/passkey/options` and `POST /verification/registration/passkey`
(`app/controllers/auth/app/settings_passkeys_controller.rb`) register a new passkey after sign-in.
They check a live `ClientSettingsPasskeyEnrollment` bound to the browser and a CSRF token. They do
not verify a Turnstile token.

[Turnstile placement rules](../security/turnstile.md#placement-rules) list credential registration
as a class that requires Turnstile, and say sensitive credential-management endpoints need both
recent step-up and Turnstile unless a documented exception exists. No exception is documented for
this route.

## Open question

Decide whether the step-up that precedes enrollment is enough. Either add stealth Turnstile to the
options request, as on App passkey sign-in, or record an explicit exception in
`docs/security/turnstile.md`. Confirm where the step-up for enrollment happens before deciding.
