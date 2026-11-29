# Session Reset Policy

> **Current scope (2026-11-10):** This reset-session contract applies to retained Auth/Visa APP/ORG
> request flows. Visa owns local session and token authority; Auth owns credential ceremonies and
> does not issue general login sessions. External RPs own their browser sessions. Former Base, COM,
> and other product routes are not current Access behavior.

This document describes Rails session ID rotation (`reset_session`) as a countermeasure against
session fixation in the retained Auth/Visa APP and ORG flows. See
`adr/session-reset-on-privilege-transition.md` for the decision background.

## Purpose

The authentication entity of this application is JWT It is a cookie and is not included in the Rails
session. The Rails session maintains the flow state before authentication (OIDC/social state/nonce,
email cooldown, WebAuthn challenge, etc.) only. `reset_session` regenerates the session ID at the
time of privilege transition and prevents the session ID planted by an attacker from being reused as
authenticated (defense in depth + temporary state cleaning).

The Rails session cookie expires 31 minutes after it is issued or renewed in every environment. The
extra minute allows the cookie to remain available through the 30-minute Auth ceremony window. The
server enforces the ceremony deadline separately. Visa login sessions and tokens have their own
lifetimes.

## Reset and cleanup points

Reset the Rails session at committed Auth/Visa authentication transitions and forced sign-out
boundaries. Each surface owns its own session and cookie cleanup.

| Boundary                                           | Owner and placement                                                                                                                                                                         |
| -------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Visa root issuance after `/oidc/result` validation | Build the registered RP callback URL, reset the Visa session, then issue the committed root cookies. App session-limit resolution keeps its browser nonce until its selection is committed. |
| Auth sign-in handoff                               | After the Auth ceremony is completed and the Visa result URL is built, delete `auth_sid` and reset the Auth session before redirecting.                                                     |
| Auth step-up completion or cancellation            | After the step-up transition is committed and its redirect target is built, delete `auth_sid` and reset the Auth session. Failed or refused transitions do not reset it.                    |
| Visa step-up completion                            | After constructing the completion target, delete only `auth_admission_browser_nonce`. Keep the OP root cookies and unrelated Visa session state.                                            |
| Visa refresh refusal or risk stop                  | Clear the OP cookies and reset the Visa session in each refusal branch of `refresh_access_token`; keep session reset out of the shared cookie-clearing helper.                              |
| Committed Visa OIDC logout                         | Clear OP cookies, clear `Actor`, and reset the Visa session before writing the completion marker.                                                                                           |

Per-request Visa authorization cancellation does not reset the browser session. The browser nonce is
one shared session value that may still bind another pending PAR flow; clearing it while cancelling
one transaction would invalidate those other flows. The nonce is cleared when root issuance commits.

Sign-up completion that immediately returns to sign-in retains only the admission reference and the
explicit registration-to-sign-in reference required for that next step. The subsequent Auth OIDC
handoff resets the session and removes those references.

For stale sign-out submissions after another tab has already completed logout, the browser no longer
has the access/refresh cookie state required for an authenticated logout request. The sign-out
controller lets `authenticate!` reject the request and redirect to sign-in without calling the token
revoke primitive, resetting the Rails session again, or writing a logout audit event. See
`docs/security/logout-sequence.md`.

## Ordering constraints

- Complete all transaction, binding, callback and redirect validation before resetting a session.
  Resolve redirect targets into local values first, then reset and perform the committed cookie or
  redirect work.
- Auth step-up consumes the WebAuthn challenge and commits the step-up transition before deleting
  `auth_sid` and resetting the Auth session. Failure and refusal responses retain the existing
  failure state needed for their established refusal handling.
- Visa step-up computes its completion target before deleting only the browser nonce. It does not
  reset the whole Visa session because the OP root and other Visa session state remain in use.
- Refresh refusal clears cookies and resets the Visa session only in the three explicit failure
  branches. `clear_auth_cookies!` is also used by logout, where cleanup order is owned by the logout
  flow.
- `clear_oidc_logout_browser!` clears cookies, clears `Actor`, resets the session, and only then
  writes `OIDC_LOGOUT_COMPLETED_SESSION_KEY`.

## Non-goals

The following transitions have distinct ownership or policy and must not be inferred from generic
Rails session rotation:

- Auth ORG provider callbacks and Visa OIDC session completion retain their explicit admission,
  callback, and session boundaries.
- external RP callback and browser-session handling are outside this repository.
- AAL promotion without going through `consume_step_up_session!` (risk enforcement, self-promotion
  when registering credentials).

## Credential and authenticator change invalidation

`reset_session` is not the session invalidation primitive for credential or authenticator changes.
It prevents Rails session fixation and clears browser flow state, but it does not revoke other
database-backed sessions and does not invalidate already-recorded step-up freshness.

Credential-equivalent changes use `CredentialSecurityTransition`:

- MFA level change, MFA disable, MFA reset, email verification, and secret credential removal call
  the shared transition service.
- The current browser session is retained by default so the user can complete the settings flow.
- Other active tokens for the same actor are revoked through `AuthenticationSessionRevoker`.
- Step-up freshness fields on all affected tokens are cleared through
  `IdentityStepUpCeremonyFreshnessRevoker`.
- Persisted step-up session rows for the affected tokens are expired.
- A durable Chronicle record is written with `ClientChronicleEvent::CREDENTIAL_SECURITY_TRANSITION`
  or `OperatorChronicleEvent::CREDENTIAL_SECURITY_TRANSITION`.

The transition record must not contain raw cookies, OTPs, CSRF tokens, recovery codes, bearer
tokens, password values, or secret credential values. It records the reason, surface, request id
when available, and aggregate revoked session / step-up counts.

Password rotation is intentionally disabled in the former identity-management design. Access has no
Base identity route for that operation; any future local credential route requires its own accepted
contract and implementation.

MFA reset in the self-service settings flow means reset to `NOTHING`: the current session remains
usable, other active sessions are revoked, and existing step-up freshness is cleared. Operator
mediated account recovery remains a separate flow and must not be inferred from this self-service
reset route.

Step-up satisfaction remains server-side only. A prior step-up grant is usable only while the token
is still usable and the stored scope, AAL, method, purpose, audience, and session binding match the
current requirement. After a credential transition, the stored freshness is cleared, so an old grant
cannot authorize a later sensitive action.

Email verification in a retained Auth APP settings flow is a credential-equivalent transition. The
verification completion request retains the completing session, revokes other sessions for the same
actor, clears old step-up freshness, expires persisted step-up rows, and records a durable
credential transition audit entry.

## Remaining audit taxonomy risk

The durable event currently closed by implementation is `credential_security_transition.<reason>`
through Chronicle/IdentityAudit. The following taxonomy names still need a first-class durable
bridge before they can be treated as fully closed:

| Event                                           | Current status                                                                                    | Release risk                                                          |
| ----------------------------------------------- | ------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------- |
| `auth.step_up.required_missing`                 | Enforced by the step-up gate; durable taxonomy bridge not centralized.                            | Non-blocking if request denial evidence remains green.                |
| `auth.step_up.intent_mismatch`                  | Step-up intent rejects mismatched return targets; durable taxonomy bridge not centralized.        | Non-blocking.                                                         |
| `auth.csrf.rejected`                            | JSON requests now fail closed with `403`; durable taxonomy bridge not centralized.                | Non-blocking remaining risk for this release.                         |
| `auth.redirect.rejected`                        | `path_target.rejected` is emitted at authentication pt call sites.                                | Closed for pt rejection, broader taxonomy naming remains a follow-up. |
| `auth.authorization.denied`                     | Action Policy denial is enforced by controller pipeline; durable taxonomy bridge not centralized. | Non-blocking if IDOR request matrix remains green.                    |
| `security.sensitive_action.allowed`             | Not emitted as a durable taxonomy event.                                                          | Non-blocking; add only with a logging schema and retention owner.     |
| `security.sensitive_action.denied`              | Not emitted as a durable taxonomy event.                                                          | Non-blocking; add only with a logging schema and retention owner.     |
| `auth.sessions.revoked_after_credential_change` | Captured as aggregate counts on credential transition records.                                    | Closed as aggregate, not per-session event.                           |
| `auth.step_up.revoked_after_credential_change`  | Captured as aggregate counts on credential transition records.                                    | Closed as aggregate, not per-grant event.                             |

## Related

- `adr/session-reset-on-privilege-transition.md`
- `docs/security/step-up-mfa-status.md`
- `docs/security/sign-in-sequence.md`
