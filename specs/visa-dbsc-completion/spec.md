# Visa DBSC completion

Status: implementing (accepted by owner, 2026-11-22). T-1 through T-7 are implemented locally. The
owner approved the U-1 root ownership decision and the U-3 local migration scope. Windows TPM and
end-to-end RP evidence remain open. See [Implementation handoff](#implementation-handoff).

Governing decision:
[`adr/dbsc-scope-authentication-refresh-tokens.md`](../../adr/dbsc-scope-authentication-refresh-tokens.md)
(DBSC applies to Visa OP login sessions; once a session is bound, every refresh verifies the DBSC
proof and a failure refuses the refresh and revokes the session; binding is decided by the recorded
binding, never by the request). Protocol context:
[`docs/architecture/dbsc.md`](../../docs/architecture/dbsc.md).

## Purpose

Make Device Bound Session Credentials (DBSC) actually protect Visa OP browser sessions on App and
Org: a session that a browser binds to its device key must not be refreshable with copied cookies
alone. Today DBSC never activates, and its enforcement could be bypassed if it did.

Users: people signing in through Visa (App) and operators signing in through Visa (Org).

DBSC is a required capability of this site, applied as progressive enhancement (owner, 2026-11-22):
a browser that supports DBSC uses it; a browser that does not support it, or that declines
registration, keeps exactly the same behavior as an unbound session today. DBSC is never a
precondition for signing in, staying signed in or using any feature, and the site provides no
setting to turn DBSC off.

## Current state (observed 2026-11-22, `1835e332a` plus working tree)

- O-1: No registration offer at sign-in. The `Secure-Session-Registration` header is sent only by
  `OpBrowserSessionRequest#refresh_access_token` (via `issue_dbsc_registration_header_for`). The
  sign-in advertisement in `AuthenticationBase` was removed in `727cdb560` (2026-11-13). The sign-in
  completion controllers (`Visa::{App,Org}::Oidc::ResultsController`,
  `Visa::App::Sign::In::ResolutionsController`) set root cookies in `set_root_cookies!` without
  offering registration. A development sign-in on 2026-11-22 left the root unbound with no
  challenge.
- O-2: Nothing calls `POST /edge/v0/token/refresh` in Access or Governance browser code, and the
  endpoint requires a CSRF token (`require_authenticity_token_for_unsafe_request!`); a same-origin
  `fetch` from a page without a token was refused (`security.csrf.request_blocked`, 422).
- O-3: The DBSC endpoint (`Visa::{App,Org}::Edge::V0::Token::DbscController`) inherits the same CSRF
  requirement. A browser-initiated DBSC registration or renewal carries no CSRF token, so it is
  refused (recorded earlier in `plans/backlog/visa-dbsc-registration-csrf.md`).
- O-4: The bound cookie is forgeable. Its value is always `dbsc_session_id` (`set_dbsc_cookie!`), it
  never changes, and `dbsc_payload_for` returns that identifier in the authenticated status response
  (`/edge/v0/token/check`). Refresh of a bound root only compares the cookie with `dbsc_session_id`
  (`browser_refresh_binding_allowed?`). Anyone holding copied cookies can keep presenting the value
  without the device key.
- O-5: Registration and renewal share one challenge column (`dbsc_challenge`) and one audience.
  Replacement of a bound key is refused since 2026-11-22 (`already_bound`), but a renewal challenge
  is still accepted by the registration proof check.
- O-6: Device-level binding is never written. `DeviceSessionable#bind_dbsc!` has no production
  caller, so the `device.dbsc_bound?` branch in `browser_refresh_binding_allowed?` is unreachable.

## Scope

- Visa OP browser sessions, App and Org: registration offer, registration, bound-cookie issuance and
  renewal, and refresh enforcement for bound sessions.
- CSRF treatment of the DBSC endpoint only.
- Storage needed for the bound-cookie secret and separated challenges.
- Tests, documentation and backlog updates listed under acceptance.

## Exclusions

- RP DBSC (Base App and Org) and Preference DBSC retirement.
- Who calls `POST /edge/v0/token/refresh` and its CSRF treatment (U-2); DBSC acceptance does not
  depend on it.
- Key storage on the device, Linux TPM support, and KMS or signing-key work.
- Changing access-token or refresh-token lifetimes.

## Decisions for this change

- D-1: The bound cookie carries a fresh random secret (at least 128 bits) issued at registration and
  at each successful renewal. The server stores only a digest and its expiry. `dbsc_session_id`
  stays an identifier and is never accepted as proof.
- D-2: Registration and renewal challenges are distinct: a challenge issued for one purpose cannot
  satisfy the other, and each is single use and time-bounded. The owner approved accepting a missing
  `iat` for Visa DBSC proofs. A present `iat` must still pass the existing numeric and time-window
  checks. The exact endpoint `aud`, live challenge and signature remain required.
- D-3: Visa offers registration at sign-in completion for an unbound root, with a fresh registration
  challenge, on the same origin that holds the session cookies.
- D-4: The DBSC endpoint accepts browser-initiated requests without a session CSRF token only when
  Rails' origin and Fetch Metadata checks pass (same-origin) and the request carries a valid DBSC
  proof for the stored challenge. Cross-site requests are refused. No `skip_forgery_protection` or
  `skip_before_action`; the exception is explicit, narrow and registered in the existing
  forgery-protection invariant test with its reason.
- D-5: Key replacement on a bound session stays refused (`already_bound`); a device that loses its
  key signs in again (accepted risk in `docs/backlog/2026-11-10-dbsc-verification-experiments.md`).
- D-6: Progressive enhancement. Every unbound root is offered registration; nothing requires the
  browser to accept. A session that is never bound has the same sign-in, refresh, single sign-on,
  sign-out, cookie lifetimes and user-visible behavior as before this change, with no added prompt,
  error, delay or refusal. Only a session that became bound is subject to DBSC enforcement (ADR).
- D-7: No switch to disable DBSC. No environment variable, credential, feature flag (including
  Flipper), configuration value or administrative setting may disable the registration offer,
  registration, renewal or enforcement. Availability depends only on the browser and the recorded
  binding. (A 2026-11-22 search found no such switch today; keep it that way.)

## Implementation decisions and remaining questions

- U-1: Resolved (owner, 2026-11-22). Visa roots own DBSC binding in App and Org. Ordinary browser
  refresh checks the bound credential recorded for the root. The Device Session DBSC enforcement
  branch was removed and its existing columns retained.
- U-2: Resolved separately (owner, 2026-11-27). Visa removed the explicit browser refresh and status
  endpoints without aliases. See the [DBSC architecture document](../../docs/architecture/dbsc.md)
  for server-side refresh and the retained DBSC endpoint.
- U-3: Resolved for local implementation (owner, 2026-11-22). Each Visa realm stores one NOT NULL
  bound-cookie credential row per root and one NOT NULL challenge row per root and purpose. The
  additive migrations need no credential backfill. A previously bound root without a credential can
  renew using the stored key or will fail closed on token refresh. Shared DB application remains
  outside the approved local scope.

## Acceptance

Each criterion applies to App and Org unless stated.

- AC-1: Completing sign-in on Visa for an unbound root returns `Secure-Session-Registration` with a
  fresh registration challenge and the DBSC endpoint path. A bound root receives no registration
  offer.
- AC-2: A same-origin browser registration with a valid proof and no CSRF token returns 201, stores
  the key, marks the root bound and sets the bound cookie. The same request marked cross-site is
  refused without state change. Tests run with forgery protection enabled.
- AC-3: Registration on an already bound root is refused with `already_bound` and leaves the stored
  key, session identifier, status and bound-cookie state unchanged (existing behavior, kept).
- AC-4: The bound cookie value differs from `dbsc_session_id`, is unpredictable, changes on every
  successful renewal, and only its digest is stored. The status response does not reveal it.
- AC-5: Refresh of a bound root succeeds only with the current, unexpired bound-cookie secret.
  Presenting `dbsc_session_id`, a previous secret, an expired secret, or no secret refuses the
  refresh and revokes the session, as the ADR requires. Test the expiry just before, at and just
  after the boundary.
- AC-6: A registration challenge cannot complete renewal and a renewal challenge cannot complete
  registration. A used challenge is refused on reuse. A challenge just before, at and just after its
  lifetime boundary behaves accordingly.
- AC-7: Renewal (the browser-driven DBSC refresh with `Sec-Secure-Session-Id`) succeeds only with a
  proof signed by the stored key for the stored session identifier; a proof by another key, for
  another session identifier, or carrying a new `jwk` header is refused and the stored key is
  unchanged. A refused proof never rotates or consumes the refresh token.
- AC-8: Refresh-token rotation preserves the binding (key, session identifier, bound-cookie state)
  so a bound session stays bound across rotations.
- AC-9: U-1 is resolved and its outcome is implemented and tested; no unreachable binding branch
  remains.
- AC-10: Manual browser evidence: on Windows Chrome with a TPM, sign-in binds the session
  (registration 201) and experiments 1 and 1b in
  `docs/backlog/2026-11-10-dbsc-verification-experiments.md` behave as expected. Linux Chrome with
  the software-key testing flag may be used for functional checks only; it does not prove key
  protection. Results are recorded in `evidence/`.
- AC-11: `docs/architecture/dbsc.md`, the DBSC ADR (amendment if behavior narrows or extends it),
  `plans/backlog/visa-dbsc-registration-csrf.md` and the DBSC backlog entries reflect the result.
- AC-12: A browser without DBSC support (the registration offer is ignored) completes sign-in,
  repeated refresh before, at and after the registration challenge lifetime, single sign-on to an
  RP, and sign-out with the same responses, cookies and lifetimes as an unbound session before this
  change; the root is never revoked or refused because registration did not happen.
- AC-13: A browser that starts registration but fails (invalid proof, expired challenge, cross-site)
  leaves the session unbound and fully usable as in AC-12.
- AC-14: No code path reads an environment variable, credential, feature flag or configuration value
  to decide whether DBSC is offered or enforced; a static check or test guards this.

## Risks

- Enabling the registration offer (D-3) before D-1 lands would advertise protection that copied
  cookies can bypass (O-4). D-1 and AC-4/AC-5 must land before or with AC-1.
- A browser-initiated request without CSRF token (D-4) widens what the endpoint accepts; the proof
  and same-origin checks are the controls, and both must be tested to fail closed.
- Bound sessions end when the device key is lost (accepted risk).
- Browser support is limited: Chrome on Windows ships DBSC; macOS follows; Linux has no TPM support
  and only a testing flag with software keys.

## Tasks (ordered; each leaves a coherent, tested state)

1. T-1 (D-1, U-3): bound-cookie secret storage, issuance at registration and renewal, and refresh
   enforcement. Covers AC-4, AC-5, AC-8. Present the storage design and migration plan for approval
   first.
2. T-2 (D-2): separated, single-use challenges. Covers AC-6, AC-7.
3. T-3 (D-4): narrow CSRF treatment of the DBSC endpoint. Covers AC-2.
4. T-4 (D-3, D-6): registration offer at sign-in completion. Covers AC-1, AC-12, AC-13. Requires T-1
   to T-3.
5. T-5 (U-1): device-level binding outcome. Covers AC-9.
6. T-6 (D-7): guard against a DBSC disable switch. Covers AC-14.
7. T-7: documentation and backlog updates (AC-11); hand the manual checks (AC-10) to the owner.

## Approved development endpoint cutover (2026-11-22)

App and Org use `POST /dbsc/session` for registration and renewal. New registrations return that URL
as the refresh destination. Each realm requires its exact endpoint audience. The owner approved
removing the temporary `POST /edge/v0/token/dbsc` renewal route while development is in progress.
Browsers registered to that URL must register again after a fresh sign-in.
[DBSC architecture](../../docs/architecture/dbsc.md#development-cutover) Chromium request header
compatibility remains pending.

## Verification

- Request-level tests for the DBSC endpoint, refresh endpoint and sign-in completion controllers on
  both realms, using locally generated keys only; follow `generic/testing.mdc` and keep forgery
  protection enabled where AC-2 requires it.
- Existing suites stay green: `test/services/dbsc`,
  `test/controllers/op_browser_session_request_test.rb`,
  `test/controllers/dbsc_header_boundary_test.rb`,
  `test/controllers/concerns/dbsc_registration_endpoint_wiring_test.rb`, and the forgery-protection
  invariant tests.
- Migration up and down on development and test databases, `bin/rails db:verify_no_schema_drift`,
  `bin/rubocop` on changed files.
- Manual browser checks per AC-10, recorded in `evidence/` with the full `git rev-parse HEAD`.

## Traceability

High-risk change: the implementer keeps this table current, naming the tests and evidence that cover
each criterion and its disposition (`open`, `met`, `blocked`, `excluded`). A named test is not
evidence that it passed; record results in `evidence/`.

| AC    | Tests                                                                                                                           | Evidence                                                                                                                                                        | Disposition |
| ----- | ------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------- |
| AC-1  | `test/controllers/visa/app/oidc/results_controller_test.rb`, `test/controllers/visa/app/sign/in/resolutions_controller_test.rb` | [T-2 through T-4 verification](../../evidence/2026-11-22-visa-dbsc-handoff-T4C8.md)                                                                             | met         |
| AC-2  | `test/controllers/dbsc_controller_test.rb`, `test/security/invariants/csrf_verification_strategy_invariant_test.rb`             | [T-2 through T-4 verification](../../evidence/2026-11-22-visa-dbsc-handoff-T4C8.md)                                                                             | met         |
| AC-3  | `test/services/dbsc/registration_service_test.rb`, `test/controllers/op_browser_session_request_test.rb`                        | [T-2 through T-4 verification](../../evidence/2026-11-22-visa-dbsc-handoff-T4C8.md)                                                                             | met         |
| AC-4  | `test/controllers/op_browser_session_request_test.rb`, `test/controllers/dbsc_controller_test.rb`                               | [T-1 verification](../../evidence/2026-11-22-visa-dbsc-credential-T1A4.md)                                                                                      | met         |
| AC-5  | `test/controllers/op_browser_session_request_test.rb`, `test/controllers/dbsc_controller_test.rb`                               | [T-1 verification](../../evidence/2026-11-22-visa-dbsc-credential-T1A4.md)                                                                                      | met         |
| AC-6  | `test/controllers/op_browser_session_request_test.rb`, `test/integration/visa_roots_test.rb`                                    | [T-2 through T-4 verification](../../evidence/2026-11-22-visa-dbsc-handoff-T4C8.md)                                                                             | met         |
| AC-7  | `test/controllers/op_browser_session_request_test.rb`, `test/services/dbsc/verification_service_test.rb`                        | [T-2 through T-4 verification](../../evidence/2026-11-22-visa-dbsc-handoff-T4C8.md)                                                                             | met         |
| AC-8  | `test/controllers/op_browser_session_request_test.rb`, `test/models/concerns/refresh_tokenable_test.rb`                         | [T-1 verification](../../evidence/2026-11-22-visa-dbsc-credential-T1A4.md), [T-2 through T-4 verification](../../evidence/2026-11-22-visa-dbsc-handoff-T4C8.md) | met         |
| AC-9  | `test/controllers/op_browser_session_request_test.rb`                                                                           | [T-5 through T-7 verification](../../evidence/2026-11-22-visa-dbsc-root-ownership-T5R7.md)                                                                      | met         |
| AC-10 | manual                                                                                                                          | [T-2 through T-4 verification](../../evidence/2026-11-22-visa-dbsc-handoff-T4C8.md)                                                                             | open        |
| AC-11 | documentation                                                                                                                   | [T-5 through T-7 verification](../../evidence/2026-11-22-visa-dbsc-root-ownership-T5R7.md)                                                                      | met         |
| AC-12 | `test/controllers/op_browser_session_request_test.rb`, sign-in callback and existing logout tests                               | [T-2 through T-4 verification](../../evidence/2026-11-22-visa-dbsc-handoff-T4C8.md)                                                                             | open        |
| AC-13 | `test/controllers/op_browser_session_request_test.rb`, `test/controllers/dbsc_controller_test.rb`                               | [T-2 through T-4 verification](../../evidence/2026-11-22-visa-dbsc-handoff-T4C8.md)                                                                             | open        |
| AC-14 | `test/security/invariants/visa_dbsc_availability_invariant_test.rb`                                                             | [T-5 through T-7 verification](../../evidence/2026-11-22-visa-dbsc-root-ownership-T5R7.md)                                                                      | met         |

## Implementation handoff

For the implementing agent:

- Read `AGENTS.md` first and follow its Task Rule Index. At least:
  `generic/rails-change-discipline.mdc`, `generic/controllers.mdc`,
  `project/controller-inheritance.mdc`, `project/surfaces.mdc`,
  `generic/authentication-boundaries.mdc`, `generic/absolute-rules.mdc`, `generic/fail-fast.mdc`,
  `generic/no-silent-fallback.mdc`, `project/regression-guards.mdc`, `generic/rails-concerns.mdc`,
  `generic/migrations.mdc`, `generic/data-shape-design.mdc`, `generic/testing.mdc`,
  `generic/no-test-only-code.mdc`, `project/static-invariant-guards.mdc`,
  `generic/repository-language.mdc`, `adr/application-logging-boundary.md` and
  `docs/security/observability-boundary.md`.
- Work in the current worktree. Other agents are writing in it; preserve unrelated staged, unstaged
  and untracked changes, do not stash, and do not commit.
- Follow the task order. Stop and report for owner decisions at T-1 (storage design and migration
  plan, U-3) and T-5 (U-1) before changing schema or removing code.
- Keep App and Org separate per surface rules; share only through an explicit realm-neutral
  abstraction.
- Never log or print keys, proofs, challenges, cookie values or tokens.
- After each task, run the narrowest relevant tests and `bin/rubocop` on changed files; update the
  Traceability table and this spec's status (`implementing`, then `verified` when acceptance has
  evidence). Report changed files, verification results, and anything failed, skipped or unverified,
  separating pre-existing failures from new ones.
