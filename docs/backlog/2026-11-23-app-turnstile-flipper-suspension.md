# Allow operators to suspend APP authentication Turnstile through a shared Concern

Status: Proposed. Owner: Access APP authentication and operations.

An outage can prevent the browser from obtaining a token or prevent Access from contacting Siteverify. The existing [degradation policy](../../app/services/turnstile_degradation.rb) only handles verifier-classified upstream failures. Several APP controllers call the ceremony verifier directly. Neither mechanism gives operators a consistent way to continue APP sign-up and sign-in during a widget outage.

## Proposal

- Register an APP-scoped, default-off suspension flag in the [Flipper catalogue](../../app/values/feature_flags.rb). Keep the existing degraded-mode flag's narrower semantics. Define precedence explicitly and preserve other surfaces' policy.
- Extend the existing [CloudflareTurnstile Concern](../../app/controllers/concerns/cloudflare_turnstile.rb) as the shared controller entry point for ceremony-bound visible and stealth checks and page rendering policy. Migrate protected APP email, telephone, secret and social confirmation actions. Use the same entry point for [primary passkey](2026-11-23-app-passkey-sign-in-stealth-turnstile.md) and [second-factor verification](2026-11-23-app-sign-in-second-factor-turnstile.md) when enabled.
- An authorized operator explicitly enables suspension during an incident. While active, pages allow submission without loading the widget or waiting for its token, and protected actions can proceed without contacting Cloudflare. Record this outcome as suspended, distinct from a successful provider verification. Other authentication, ceremony, rate-limit, CSRF and proof checks remain mandatory.
- The server evaluates the operator-controlled flag on each protected submission. Browser input and previously rendered pages cannot grant suspension. If flag state is unavailable, enforce ordinary verification. On restoration require a fresh token; let a stale page recover without consuming an OTP or challenge.
- Use restricted operator access and a durable audit trail for activation and restoration, including actor, scope, reason and time. Make active suspension visible to operators. Document activation, monitoring of abuse during the incident and restoration in the owning runbook. Exclude tokens, credentials and contact values from diagnostics.

## Acceptance

Exercise representative public routes and both widget modes under normal enforcement, existing outage-only degradation, explicit suspension and restoration. Include a widget that never loads, unavailable Siteverify, a missing token, an invalid token, unavailable flag storage, and flag changes between page render and submission. Demonstrate that only explicit suspension admits a tokenless submission to the remaining checks, invalid credentials still fail, and restoring enforcement takes effect on the next submission. Verify coverage of every in-scope controller and confirm other surfaces retain their existing behavior.
