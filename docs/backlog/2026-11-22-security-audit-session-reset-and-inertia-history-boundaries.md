# Re-audit Rails session reset and history clearing at authentication boundaries

Status: session-reset implementation and boundary audit complete; required Rails verification blocked on 2026-11-23.
Baseline: `55c80660ae4a197f784f44cd7b4e17ea8d8ccded` plus working tree.
Related:
[`2026-11-22-security-audit-inertia-logout-clear-history-gaps.md`](2026-11-22-security-audit-inertia-logout-clear-history-gaps.md),
[`2026-11-19-remove-inertia-rails.md`](2026-11-19-remove-inertia-rails.md),
[`2026-11-18-security-review-session-expiry-and-revocation.md`](2026-11-18-security-review-session-expiry-and-revocation.md).
The same audit is recorded in Governance, Press and Sphere; each repository owns its own result.

## Task

Verify, path by path, that every OP authentication boundary on every surface (password, passkey,
OTP, social callback, sign-up completion, FAPI authorization result) of this repository:

1. resists session fixation (the authenticated state cannot be bound to an identifier an attacker
   obtained or planted before sign-in);
2. calls `reset_session` at sign-in, sign-out and forced sign-out (credential expiry, revocation,
   invalid credential), before writing any post-boundary session value;
3. leaves no signed-in page restorable from browser history after sign-out.

Enumerate the boundaries from code, not from this entry. Report each as compliant, gap or not
applicable, with file and line. Record observations in `evidence/`; fix only after a scoped decision.

## Checklist per boundary

- Authentication state lives in a credential issued fresh at the boundary (not in the Rails session),
  and no authentication decision reads a pre-sign-in session value.
- Session and credential cookies keep `__Host-` naming, host-only scope, `Secure` and `HttpOnly` in
  production (`lib/jit_session_cookie_config.rb`, `authentication_cookie_name.rb`).
- `reset_session` runs at the boundary. Ceremony state needed to finish sign-in is read before the
  reset; nothing from the pre-sign-in ceremony survives it unless explicitly rewritten.
- Sign-out also revokes the server-side root or token record. `reset_session` on the cookie store
  does not invalidate copies of an old cookie, so it is cleanup, not revocation.
- Access no longer renders Inertia pages. Its Visa layouts disable Turbo snapshots and Visa
  authority responses use `Cache-Control: no-store`; the removal backlog tracks that scoped history
  verification. This does not complete the broader sign-in/session-boundary audit.

## Starting observations (2026-11-22, read-only, not exhaustive)

- Sign-in: `set_root_cookies!` in `base_fapi_authorization_result.rb:61-62` and
  `base_fapi_authorization_response.rb:29` issues fresh access, refresh and DBSC cookies but does not
  call `reset_session`. Pre-sign-in session values (`SignInSequenceCarrier`,
  `Webauthn::ChallengeStore`, `BaseFapiAuthAdmission::SESSION_KEY`, registration state) therefore
  remain after sign-in. No exploit was found; the gap is consistency and residual state.
- Social callback and sign-up completion paths were not traced to their cookie issuance.
- At the read-only baseline, sign-out already called `reset_session`, and Auth sign cancellation
  reset at `auth/app/sign/cancellations_controller.rb:39`. The Inertia history gap was tracked by
  the removal backlog; the authentication-boundary reset audit remained open at that time.

## Resolution (2026-11-23)

- Visa App and Org reset the Visa Rails session only after a validated result commits root issuance;
  App PendingResolution retains the browser nonce until the selected session termination commits.
- Auth App and Org OIDC handoff delete `auth_sid` and reset the Auth session after ceremony completion
  and result URL construction. Auth step-up completion and committed cancellation perform the same
  Auth-owned cleanup.
- Visa refresh refusal, post-risk inactivity and risk-stop branches clear OP cookies and reset the
  Visa session. The shared cookie helper remains session-neutral.
- Visa step-up completion deletes only the admission nonce. Per-request Visa cancellations retain
  it because another pending PAR can still depend on the shared browser marker.
- Committed OIDC logout keeps its cookie/Actor/session reset ordering. An unauthenticated cross-site
  no-hint GET leaves OP cookies and the Visa session untouched.
- Email and telephone registration-to-sign-in retain only the references needed for the immediate
  sign-in step; the following handoff clears them. `base_fapi_authorization_response.rb` has no live
  callers and remains outside the active result path.
- Detailed boundary status and verification results: [session-reset boundary audit](../../evidence/2026-11-23-auth-boundary-session-reset-R7K4.md).
- Required Rails tests have not reached their assertions: the trusted environment setup was blocked
  by automatic approval review, and the sandbox cannot reach the healthy PostgreSQL socket inside
  the development container. The code changes and source audit are complete; test verification is
  pending an approved environment.
