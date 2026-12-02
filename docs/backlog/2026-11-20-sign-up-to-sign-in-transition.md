# Sign-Up to Sign-In Transition (2026-11-20)

Owner: Access (`auth`) with Governance (registration). Status: **decided** (owner, 2026-11-30;
recorded in `adr/sign-up-finalization-in-auth.md`).

## Current behaviour and decisions

- 2026-10-18, `adr/sign-in-first-and-sign-up-handoff.md`: a completed registration enters the
  canonical Sign In admission through a system-originated handoff; automatic sign-in was the
  intended experience when the registration proof satisfies the Sign In rules.
- 2026-11-19 (owner), `adr/sign-up-finalization-in-auth.md`, commit `f633c5bac`: email confirmation
  and birthdate create the App account through H1/H2; Auth then returns the browser to ordinary
  sign-in. Account creation produces no authentication evidence and no Base session; both come from
  that separate sign-in. If the H2 return is interrupted after commit, the account remains available
  for sign-in.
- Code: `Auth::App::BaseAppEmailRegistrationAnswersController#complete_registration` returns
  `auth_app_sign_in_path` (the 2026-11-19 decision, not a stub).

## Problem

Users must sign in again right after signing up, which the owner sees as a cause of drop-off. The
owner and Claude agree that a separate sign-in is the safer design (one place issues sessions and
enforces MFA, limits and refusals; failures stay simple), but the extra step costs users.

## Findings so far

- NIST SP 800-63-4 (800-63A enrolment, 800-63B authentication), read 2026-11-20: no requirement
  either for or against signing the user in at the end of sign-up. 800-63B treats a session as
  starting after authentication, which matches the 2026-11-19 decision. Sections 4.1 and the start
  of section 5 of 800-63B were not fully retrieved.
- No other guideline checked yet (for example OWASP ASVS or the OWASP Authentication Cheat Sheet).

## Options (not decided)

1. Keep the separate sign-in and reduce the steps: open sign-in with the registered address
   prefilled (the `login_hint` idea) and, where allowed, start sending the sign-in code at once, so
   the user only enters the code. The authentication evidence still comes from sign-in.
2. Return to the 2026-10-18 design: a system-originated handoff from the completed registration into
   the same Sign In admission, without a user step. Requires reviewing the 2026-11-19 reasons (no
   authentication evidence from registration, simple failure domains).
3. Keep today's behaviour.

## Affinity proposal (2026-11-22)

When Auth verifies that email registration has completed, record only the registration method
(`email`) in the browser's Affinity for that exact Auth FQDN. Keep Affinity independent of
Cookie Consent and account records. Leave the email address and account identifiers out of
Affinity. Registration and sign-in remain separate, and the user starts the sign-in flow
explicitly. The hint never prefills an address or sends a sign-in code.

On the next sign-in screen at the same FQDN, Auth reads Affinity on the server and presents
email first if that method is available. Keep the other available methods selectable. When the
hint is missing, invalid, or unavailable, use the normal method order.

Prefer passing the ordered methods as existing server-rendered page data. Frontend JavaScript
receives the presentation order only. Keep the Affinity cookie and stored record server-side,
and leave the hint out of URL fragments. A fragment is visible to page scripts and editable by
the browser user. This presentation hint never influences admission, authentication, or method
availability.

This option remains a proposal. No implementation is requested.

## Next step

Find an external implementation guideline for the sign-up-to-sign-in transition (OWASP, OpenID
Foundation guidance for `prompt=create`, platform guidance), then let the owner choose.

## Resolution (2026-11-30)

Owner decision recorded in `adr/sign-up-finalization-in-auth.md` ("Unified automatic sign-in
handoff and three-layer step binding for App registration"):

- All four App sign-up paths (email, telephone, Google, and Apple) complete directly into
  automatic sign-in via the same shared authentication-evidence and OIDC handoff component used by
  Sign In (`record_authentication_evidence!` → `auth_app_sign_oidc_handoff_path` → Visa
  `/oidc/result` → `AuthenticationBase#log_in`).
- Governance returns `sub` and the authentication epoch (`aep` in H2 for email/Google/Apple;
  `authentication_epoch` in `registration_credential` for telephone).
- Existing-account responses (`sign_in_instead`) continue to redirect to ordinary sign-in without
  recording authentication evidence.
- Before implementing the Rails changes, align all four App sign-up paths on three-layer step
  binding (database-backed state machine, Rails session, and `?ceremony=...` GET parameter page
  binding).
