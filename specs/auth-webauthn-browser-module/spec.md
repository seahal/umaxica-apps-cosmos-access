# Auth WebAuthn browser module

Status: verified for the Auth WebAuthn scope on 2026-11-25. Authorized by the repository owner in
conversation on 2026-11-25. The repository-wide CI failures outside this scope are recorded in the
verification evidence.

## Purpose

Rebuild the browser side of every Auth passkey ceremony as one shared, dependency-free WebAuthn
module so that Turbo and Stimulus can be removed from Access without breaking passkeys, CSP stays
strict, and the ceremony logic is unit-testable.

Today the ceremony logic is duplicated: `app/javascript/controllers/passkey_controller.js`
(Stimulus) serves four screens, and
`app/views/auth/app/base_app_telephone_registration_passkeys/show.html.erb` carries a separate
inline `<script>` with weaker validation and hard-coded Japanese copy. The working tree also no
longer pins Stimulus in `config/importmap.rb`, so the Stimulus path cannot be relied on.

## Users and screens in scope

| Screen                    | View                                                                        | Ceremony    |
| ------------------------- | --------------------------------------------------------------------------- | ----------- |
| App sign-in               | `app/views/auth/app/sign/in/passkeys/new.html.erb`                          | assertion   |
| Org sign-in               | `app/views/auth/org/sign/in/passkeys/new.html.erb`                          | assertion   |
| Step-up (app and org)     | `app/views/auth/shared/step_up_passkey.html.erb`                            | assertion   |
| Settings: add passkey     | `app/views/auth/app/settings_passkeys/new.html.erb`                         | attestation |
| Telephone sign-up passkey | `app/views/auth/app/base_app_telephone_registration_passkeys/show.html.erb` | attestation |

## Scope

1. **Module structure** under an Auth-only asset path (for example
   `app/assets/javascripts/auth/webauthn/`), plain ES modules without Stimulus, Turbo or third-party
   runtime dependencies:
   - `codec` — base64url and option/credential (de)serialization. Uses the browser's
     `PublicKeyCredential.parse*OptionsFromJSON` / `toJSON()` when present, otherwise a local codec
     with identical output.
   - `ceremony` — `register(options, credentials)` and `authenticate(options, credentials)`;
     validates server options, calls `credentials.create` / `credentials.get`, returns the
     serialized payload. No DOM or network access; the credentials container is a parameter.
   - `transport` — fetches options (`POST` with `X-CSRF-Token`) and delivers the result. Delivery is
     selected by `data-webauthn-submit`: `form` (fill hidden fields, normal form POST; the only mode
     used in this change) and `fetch` (POST, follow returned `location`; defined for later use, not
     wired to any screen here).
   - `binding` — reads the `data-webauthn-*` contract from the ERB, wires `addEventListener`, shows
     i18n status messages supplied by the view.
2. **Capability and failure handling**: detect missing `PublicKeyCredential` and show an unsupported
   message without a begin button action; use `AbortController` to prevent concurrent ceremonies;
   map `NotAllowedError` (cancel/timeout), `InvalidStateError` (already registered), HTTP 410
   (ceremony ended) and HTTP 422 (input error with server message) to distinct view-supplied
   messages.
3. **Result delivery returns to normal requests**: the settings enrollment screen stops using
   `fetch` + `window.location.assign` and submits its form like the other screens, per
   `adr/cosmos-identity-without-inertia.md`.
4. **Script loading and CSP**: views load the WebAuthn entry module with a Propshaft external
   `<script type="module" src>`; Auth views and their Auth partials emit no inline scripts or inline
   event handlers, and Auth views do not load Importmap controllers. The Auth browser-history guard
   is also externalized; its pages allow the same-origin guard plus any already-required provider
   source, such as Cloudflare Turnstile. Passkey pages allow the same-origin WebAuthn module. Pages
   without a browser module or history guard keep a script-free policy. Visa and other surfaces
   never reference the WebAuthn module.
5. **CSRF (passkey endpoints only)**: the five passkey screen flows' dedicated options and result
   POSTs require a valid Rails authenticity token in the form field or `X-CSRF-Token`, in addition
   to the existing Rails Fetch Metadata and Origin checks. Other Auth endpoints and Visa keep their
   current verification behavior. Tokens are rendered after the flow's session reset points.
6. **Removal**: delete `passkey_controller.js`, the telephone screen's inline script and the
   `javascript_importmap_tags "controllers"` calls in Auth views.
7. **i18n**: every message shown by the telephone screen moves to locale keys
   (`docs/architecture/i18n.md`).

## Exclusions

- Removing Hotwire from Access-owned dependencies, configuration, and Visa views belongs to the
  separate hard cut governed by `adr/access-without-hotwire.md`. Mission Control’s private
  dependencies are a separate owner decision.
- Conditional mediation (autofill UI), Signal API, and wiring `fetch` delivery to a screen.
- Server-side WebAuthn verification changes. Existing server bugs in
  `docs/backlog/2026-11-25-app-passkey-sign-in-popup-not-shown.md` and
  `docs/backlog/2026-11-25-app-passkey-sign-in-verification-400.md` stay separate unless a contract
  change here requires touching them.

## Acceptance

- AC-1: All five screens complete their ceremony (attestation or assertion) through the shared
  module with a virtual authenticator, and the server accepts the result through a normal form POST.
- AC-2: No Auth view contains an inline `<script>`, `on*=` attribute or `javascript_importmap_tags`;
  no file outside Auth views references the WebAuthn module.
- AC-3: Responses for the five screens allow only same-origin scripts for the WebAuthn module. Auth
  screens that invoke the external history guard allow that same-origin module and any provider
  source already required by the page. An Auth screen that uses neither module does not allow
  scripts.
- AC-4: The five passkey flows' dedicated options and result POSTs reject missing or invalid form
  and `X-CSRF-Token` authenticity tokens; the page's valid token succeeds in either transport. Other
  Auth endpoints and Visa forgery behavior are unchanged.
- AC-5: User cancellation, already-registered credential, unsupported browser, HTTP 410 and HTTP 422
  each show their own view-supplied message and leave the begin control usable (410 disables it).
- AC-6: A second begin while a ceremony is running does not start a second `navigator.credentials`
  call.
- AC-7: `codec` and `ceremony` have Vitest coverage for valid options, each rejected malformed
  option shape (missing/empty challenge, wrong `pubKeyCredParams`, bad `allowCredentials` /
  `excludeCredentials` entries, null/absent optional fields), base64url padding lengths 0–3 and
  empty input, and both native-JSON and fallback codec paths producing identical payloads.
- AC-8: The telephone screen shows no hard-coded copy; its strings resolve through locale keys in
  every supported locale.
- AC-9: `passkey_controller.js` and the telephone inline script are gone; no Auth view loads
  Stimulus.

## Verification

- Vitest (`bun run test:unit`, jsdom) for `codec`, `ceremony`, `transport` and `binding` with a fake
  credentials container passed as a parameter; no test-only branches in production modules.
- Playwright Rails E2E (`e2e/rails/`) with a Chromium CDP virtual authenticator (`WebAuthn.enable`,
  `WebAuthn.addVirtualAuthenticator`) for AC-1, AC-5 (cancel via user-verification failure) and
  AC-6. The E2E host must be a secure context whose hostname matches the configured RP ID; confirm
  before writing the scenarios.
- Rails integration tests for AC-3 and AC-4 at the controller boundary.
- Static guard for AC-2 / AC-9 following `project/static-invariant-guards.mdc`.
- `bin/rubocop`, `bundle exec erb_lint --lint-all`, `bun run check`, then `bin/ci` before handoff.

## Risks and open points

- **Session reset vs. token**: a page token fails if `reset_session` runs between rendering a
  passkey page and its POST (for example `app/controllers/concerns/base_step_up_passkey.rb`,
  `base_fapi_auth_admission.rb`). Each screen's reset points must be checked before requiring a
  token; a failing screen blocks AC-4 rather than justifying a fallback.
- **Native JSON helpers**: browser support varies; the fallback codec stays mandatory and both paths
  are tested (AC-7).
- **Contract with ADR/AGENTS.md**: done 2026-11-25 by `adr/access-without-hotwire.md` and the
  matching AGENTS.md, DESIGN.md and README.md updates.
- **History guard**: `auth_ceremony_history` previously used the shared inline partial. Auth pages
  now use a separate external module and Auth partial so the existing Visa response path and CSP
  remain outside this change.
- **Auth-wide CSRF scope**: the user chose to limit this change to passkey endpoints. The broader
  Auth controller-base and verification-strategy review remains open in
  `docs/backlog/2026-11-21-csrf-protection-rethink.md`.

## Tasks

1. Confirm and retain the current AGENTS.md / ADR wording for plain-module ceremonies (done
   2026-11-25).
2. Build `codec` and `ceremony` with Vitest (AC-7).
3. Build `transport` and `binding`; migrate the five views and i18n (AC-1, AC-5, AC-6, AC-8).
4. Per-screen CSP and a token-required boundary on dedicated passkey POSTs, with integration tests
   (AC-3, AC-4).
5. Remove the Stimulus controller and inline script; static guard (AC-2, AC-9).
6. Virtual-authenticator E2E (AC-1, AC-5, AC-6); record evidence; run `bin/ci`.

## Acceptance evidence

Observed results and command scope are recorded in
[the verification record](../../evidence/2026-11-25-auth-webauthn-browser-module-PK01.md).

| Acceptance | Evidence                                                                                                                                                                                                                                            |
| ---------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| AC-1       | The dedicated `auth-webauthn*.spec.ts` Playwright suite exercises both sign-in realms, both step-up realms, settings, and telephone registration with Chromium virtual credentials and native form responses.                                       |
| AC-2, AC-9 | `auth_webauthn_browser_module_invariant_test.rb` and `hotwire_removal_test.rb` check the Auth view and module ownership boundaries.                                                                                                                 |
| AC-3, AC-4 | `passkey_browser_request_security_test.rb` covers the screen policies and the cookie-backed settings token boundary. The App browser deadline test checks token refusal in Chromium; successful E2E cases verify page tokens survive each ceremony. |
| AC-5       | `binding.test.js` and the Auth browser tests cover failure classes, retry, and the ended state. Chromium separately exercises a genuine virtual authenticator UV refusal.                                                                           |
| AC-6       | The settings E2E sends a second begin event during pending options and observes only one request and credential; `binding.test.js` covers duplicate begin while the credential call is pending.                                                     |
| AC-7       | `codec.test.js` and `ceremony.test.js` cover native and fallback serialization, option validation, and base64url boundaries.                                                                                                                        |
| AC-8       | The telephone passkey view uses explicit keys in `config/locales/en.yml` and `config/locales/ja.yml`, and the localized confirmation form is exercised in Chromium.                                                                                 |
