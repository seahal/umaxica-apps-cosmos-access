# App auth session cookie overflows 4096-byte limit

Status: Implemented on 2026-11-25. Verified with targeted Minitest suite (43 runs, 0 failures).

## Observed

- In `log/development.log`, `ActionDispatch::Cookies::CookieOverflow` occurred four times during
  app social sign-in starts on `auth.umaxica.app`:
  - `POST /social/google/session` (`google` `login`):
    `ActionDispatch::Cookies::CookieOverflow (session cookie overflowed with size 4303 bytes)`
    (lines 374987 and 376555).
  - `POST /social/apple/session` (`apple` `login`):
    `ActionDispatch::Cookies::CookieOverflow (session cookie overflowed with size 4267 bytes)`
    (lines 375127 and 377069).
- Because raising `CookieOverflow` aborts writing the updated session cookie, the browser retains
  the bloated cookie and every subsequent Google or Apple sign-in attempt overflows at the same
  size until `reset_session` runs (currently only on explicit cancellation or completed sign-in).

## Cause

- Rails uses `:cookie_store` (`config/initializers/session_store.rb`, 4096-byte encoded limit).
- Starting a new admission in `BaseFapiAuthAdmission#redeem_admission!`
  (`app/controllers/concerns/base_fapi_auth_admission.rb`) does not reset or prune stale ceremony
  keys from previous abandoned attempts.
- Switching between authentication methods or retrying accumulates multiple keys in the same
  session cookie:
  - `Webauthn::ChallengeStore` (`app/services/webauthn/challenge_store.rb`) stacks up to
    `MAX_CHALLENGES_PER_SESSION = 5` entries under `session[:passkey_challenges]` (~280 bytes JSON
    each; up to ~1.4 KB raw / ~1.9 KB encrypted + Base64).
  - Abandoned method states remain in `session`: `base_app_email_sign_in`,
    `base_app_email_registration`, `base_app_google_registration_oauth*`,
    `base_app_apple_registration_oauth*`, and `omniauth.*` keys (`omniauth.state`,
    `omniauth.nonce`, `omniauth.pkce.verifier`, `omniauth.origin`, `omniauth.params`).

## Proposed direction

- Do not stack ceremony state across attempts or methods in the auth session cookie.
- Clear stale ceremony and OmniAuth keys when redeeming a new admission (`redeem_admission!`) and
  when switching authentication methods.
- Re-evaluate `Webauthn::ChallengeStore::MAX_CHALLENGES_PER_SESSION` (keep at most the active
  challenge per ceremony session rather than stacking 5 entries) and trim redundant fields if
  still needed.

## Context

- Local checkout at diagnosis: `a78de49b62ce2327765fdacb59208c3efc4cbee7` with uncommitted
  working-tree changes.
