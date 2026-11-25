# Enforce the Auth and Visa browser ceremony deadline

Status: Accepted for implementation on 2026-11-25 by the user. Normative scope and acceptance now
live in [the open spec](../../specs/auth-visa-browser-ceremony-deadline/spec.md).

## Scope and expected behavior

Use the existing server-issued 30-minute deadline for the same authentication attempt across
Auth and Visa. A switch between Sign in and Sign up keeps the original deadline. At the deadline
and afterward, requests that would advance that attempt must be refused, including GET, POST,
and any existing form method override with an equivalent effect. An already open page may remain
visible. Do not add JavaScript, polling, a countdown, or automatic navigation.

The primary scope is the APP Sign in and Sign up browser flow. Audit the equivalent existing ORG
Sign in browser paths for the same requirement without adding an ORG registration flow. Include
only Auth and Visa human-facing screens and browser requests supporting those screens, including
provider callbacks and the existing Visa authorization submission used by the flow. Do not change
Base/RP implementation, public OAuth/OIDC protocol contracts, token or established-session
lifetimes, sign-out, or unrelated step-up flows.

Keep existing authenticated cancellation and return-to-RP handling where it only ends the attempt.
An expired request must not be implicitly converted into cancellation, silently start a new
attempt, or resume a different attempt. Recovery guidance should tell the user to start again
from the originating application and must not trust a request-supplied return URL.

## Current evidence

- The [flow checklist](../../docs/checklists/authentication-flow-integrity.md) already defines the
  immutable deadline. The [deadline value](../../app/values/admission_curfew_value.rb) compares
  against the owning database clock and treats equality as expired.
- The [Sign in](../../app/controllers/auth/app/sign/ins_controller.rb) and
  [Sign up](../../app/controllers/auth/app/sign/ups_controller.rb) entry screens use the same
  [admission resolver](../../app/controllers/auth/app/sign/in/passkeys_controller.rb), but an
  expired attempt can be reported as a generic refusal, including when the browser no longer sends
  its ceremony cookie. The [switching ADR](../../adr/sign-in-first-and-sign-up-handoff.md) separates
  user switching from the system's post-registration Sign in transition.
- The [Visa result finalizer](../../app/services/visa/app/oidc_authorization_result_finalizer.rb)
  already checks the deadline under lock before committing. That is not evidence that every
  display, callback, or submission has the same refusal and recovery behavior.
- These are worktree observations, not a confirmed production bypass. Production was unreachable
  during diagnosis. The focused Rails tests did not boot because `PUBLIC_AUTH_SERVICE_URL` was
  unset in that shell. No tests are claimed to have passed.

## Implementation sequence

1. Inventory the existing entry, method selection, contact/OTP, passkey, Secret, provider
   start/callback, switch, and registration completion requests in Auth. In Visa, map the browser
   handoff, result, session resolution, and the existing authorization form submission. Record for
   each whether it displays, advances, commits, or only terminates the attempt, and identify the
   owning deadline check. Leave already-correct paths intact.
2. Use the existing deadline and database clock. After the existing request and browser-binding
   checks, reject an expired attempt before exposing an active form or creating a challenge,
   delivery, provider request, or other progression. Preserve checks at the owning commit
   boundary, using the locked record and time after lock acquisition where applicable. Preserve
   CSRF, Origin, Fetch Metadata, browser binding, rate limits, and availability precedence. Do not
   infer an admission from an untrusted reference or require an expired cookie just to display
   safe recovery guidance. If the caller cannot safely be associated with the attempt, keep the
   generic refusal.
3. Reuse the existing localized expired response for browser pages where applicable, with HTTP
   410 for a reliably identified expired attempt. Preserve the existing response contract for
   structured submissions and protocol-facing redirects. Keep the existing no-store and referrer
   protections on refusal. Record any discrepancy between a current route and its accepted
   contract, particularly if a redirect GET consumes state, before proposing a change to that
   route's method or behavior.
4. Run the focused request and flow tests. Update the owning authentication checklist where the
   delivered behavior changes, and record verification against the tested revision and worktree.

## Acceptance and verification

- AC-1: A valid attempt works immediately before its stored deadline. At the deadline and
  immediately after, Auth no longer renders actionable Sign in or Sign up screens, and Visa no
  longer renders an actionable continuation screen for that attempt.
- AC-2: At and after the deadline, submissions and advancing callbacks cannot send new codes,
  issue challenges, consume authentication proof, create an account, or establish a browser session.
  A representative commit test holds the relevant lock across the deadline and verifies refusal
  after acquisition. Assert unchanged workflow state and absence of the corresponding side effect.
- AC-3: A pre-deadline switch works under existing rules in both APP directions without resetting
  the deadline. A switch in flight across the original deadline cannot leave an actionable
  successor. A stale request cannot affect a fresh attempt.
- AC-4: Expired screens offer a safe way to restart. Missing or mismatched browser binding remains
  a refusal without disclosing the attempt's state. Existing cancellation never grants access and
  remains available wherever the existing validated exit permits it.
- AC-5: No deadline JavaScript, new expiry field, or change to established sessions or protocol
  contracts. An already open page can remain visible, but its next advancing request is refused.

Extend request tests at the Auth and Visa boundaries, using the owning database clock for boundary
fixtures. Cover before, exactly at, and after the deadline, as well as a naturally absent ceremony
cookie. Start from [deadline boundary tests](../../test/values/admission_curfew_value_test.rb),
[Auth switching tests](../../test/controllers/auth/app/sign/toggles_controller_test.rb), and
[result acceptance tests](../../test/services/base_result_acceptance_curfew_test.rb). Use an
isolated browser flow to verify an open form and its next GET or submit without waiting 30 minutes
in real time. Run changed-file checks and the affected Auth/Visa regression tests before handoff.

## Review focus

Confirm that the inventory includes every existing browser request that can advance the attempt,
that expired and unbound requests remain distinguishable only when safe, and that the response
choice does not change an existing protocol contract. The user authorized implementation of the
attached task on 2026-11-25. The accepted spec is authoritative during implementation.
