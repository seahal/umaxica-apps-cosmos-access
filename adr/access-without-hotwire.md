# Access Uses No Hotwire (2026-11-25)

## Status

Accepted (2026-11-25), decided by the owner. Amends
`adr/cosmos-identity-without-inertia.md` (Decision 1 and Consequences).

Scope: the `umaxica-apps-cosmos-access` repository only.

## Context

`adr/cosmos-identity-without-inertia.md` removed Inertia and allowed Stimulus "only where a ceremony
needs browser APIs (for example WebAuthn)". In practice:

- Turbo is loaded only on Visa layouts, where every use is an opt-out:
  `turbo-cache-control: no-cache` and `data-turbo="false"` on session-changing forms. Turbo Drive
  turns cross-origin redirects (Visa, external IdPs) into CORS failures unless every form opts out,
  which is the same "every path must remember" duty the Inertia decision removed.
- Stimulus serves only the passkey ceremony, and uses it for little more than element lookup and
  event wiring. The telephone sign-up passkey screen already bypasses it with an inline script.
- Keeping these libraries adds runtime dependencies, an Importmap, and inline script tags to
  screens whose CSP should be as strict as possible.

## Decision

1. Access does not use Hotwire: no Turbo (Drive, Frames, Streams), no Stimulus, no
   `turbo-rails`, `stimulus-rails`, `@hotwired/*`, Strada or Turbo Native integration. No change may
   add or extend them, including `data-turbo*`, `turbo-cache-control`, `turbo_stream`,
   `turbo_frame_tag` or `data-controller` usage.
2. Screens stay server-rendered ERB with Rails forms and normal requests
   (`adr/cosmos-identity-without-inertia.md`).
3. Browser JavaScript is allowed only where a screen needs a browser API that HTML cannot reach
   (for example WebAuthn). It is written as plain ES modules without third-party runtime
   dependencies, served by Propshaft as external files, wired with `addEventListener`, and contains
   no inline scripts or inline event handlers. Each module is loaded only by the surface that owns
   it.
4. Existing Hotwire code is removal-only. The passkey ceremony is rewritten under
   `specs/auth-webauthn-browser-module/spec.md`; Turbo, Stimulus and Importmap are then removed
   from Visa layouts, `Gemfile`, `config/importmap.rb`, `config/application.rb` and
   `config/frontend_stacks.yml` as tracked in
   `docs/backlog/2026-11-25-align-auth-visa-importmap-and-turbo-policy.md`. No compatibility layer
   is kept (`generic/no-compatibility-layer.mdc`).

## Consequences

- Forms no longer need Turbo opt-outs; cross-origin redirects and Cloudflare Turnstile behave as on
  any server-rendered page.
- Screens without a browser-API need can run with a script-free CSP; ceremony screens allow only
  `'self'` scripts.
- Ceremony scripts are ordinary modules that can be unit-tested with Vitest without a framework
  harness.
- Access loses client-side navigation and partial page updates; with its small ceremony-only screen
  set, full page loads are acceptable.
- Until the removal work completes, the remaining Turbo and Stimulus code is a recorded violation,
  not a precedent.
