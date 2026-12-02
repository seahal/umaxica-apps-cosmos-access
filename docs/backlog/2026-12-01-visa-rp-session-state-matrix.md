# Visa and RP session states: the eight combinations and the decided behavior

Status: Decisions recorded and item 2 implemented and database-verified on 2026-12-01. Targeted
Visa authorization and result-continuation tests passed against the disposable PostgreSQL test
cluster (197 runs, 2,850 assertions across the combined Visa, Org, sign-up and logout regression
group).
Owner: Access (Visa App), with Base and Core as relying parties (RPs). Related:
[`2026-12-01-rp-initiated-logout-confirmation-placement.md`](2026-12-01-rp-initiated-logout-confirmation-placement.md)
(open logout question),
[`2026-12-01-visa-oidc-result-continuation-page.md`](2026-12-01-visa-oidc-result-continuation-page.md),
[`2026-11-28-visa-op-session-invisible-on-cross-site-entry.md`](2026-11-28-visa-op-session-invisible-on-cross-site-entry.md),
[`2026-11-22-visa-op-browser-session-policy.md`](2026-11-22-visa-op-browser-session-policy.md),
[`2026-11-21-development-app-visa-root-hygiene.md`](2026-11-21-development-app-visa-root-hygiene.md),
`plans/backlog/2026-12-01-op-rp-session-drift-and-logout-propagation.md`.

## Trigger

On 2026-11-30 (UTC) Firefox sign-in through Google failed at Visa `GET /oidc/result` with `400`
(`root_session_missing`). Base App had no session, but Firefox still held a Visa root. The
interactive `/oauth/authorize` recorded that root on the admission binding, and the result request,
reached through a cross-site redirect chain, carried no `SameSite=Strict` root cookie. Every retry
failed the same way. Chromium succeeded because it held no Visa root.

## Decisions

1. Source of truth: the Visa database state of the root (OP session) is authoritative. Cookies
   point at it and can disappear; they are not the basis for deciding whether the user is signed in.
   In the table, V means "an active Visa root exists in the database for this browser's device
   session".
2. V true and an RP false: the RP sign-in reuses the eligible Visa session (single sign-on). This
   is already the accepted architecture: `adr/base-auth-ceremony-and-seven-rp-boundary.md` (a valid
   Base Browser Session may satisfy OIDC SSO for `/oauth/authorize`) and
   `adr/op-auth-rp-authentication-responsibility-separation.md` (an existing valid OP session may
   satisfy the request under the `prompt` and `max_age` contract). The implementation previously
   reused a root only for `prompt=none`; eligible interactive requests now also reuse it. The
   2026-11-28 decision in
   `adr/session-token-hardening-baseline.md` (no SSO for cross-site RPs) still holds; Base and Core
   on same-site hosts receive the root cookie at `/oauth/authorize`.
3. V false and an RP true: allowed to occur (system failure, expiry, administrator stop) and must
   converge. RP refresh already fails when the Visa root is not active or its device session is not
   usable (`OidcTokenExchangeCoordinator#refresh_session_usable?`), so the RP ends within its access
   token lifetime. Whether an expired root also fails `active_status?` is unverified.
4. `id_token_hint` names which login an RP wants to end; it is not proof that the browser belongs
   to that user. A hint alone never stops a Visa session.

## The eight combinations (V = Visa, B = Base, C = Core)

| # | V | B | C | How it arises | Decided behavior |
|---|---|---|---|---|---|
| 1 | T | T | T | Signed in to both RPs | Normal. An RP logout that Visa confirms stops the root and notifies both RPs, giving #8. |
| 2 | T | T | F | Only Base used | Core sign-in reuses the Visa session (SSO), giving #1. |
| 3 | T | F | T | Only Core used | Base sign-in reuses the Visa session, giving #1. |
| 4 | T | F | F | RP-only expiry or logout, RP cookies cleared (the Firefox case) | Either RP sign-in reuses the Visa session. |
| 5 | F | T | T | Visa stopped or expired; notification missed (Base is single-attempt) | Allowed transiently; both RPs fail refresh and end. |
| 6 | F | T | F | Same | Base fails refresh and ends. |
| 7 | F | F | T | Same | Core fails refresh and ends. |
| 8 | F | F | F | Fully signed out | Normal; sign-in runs the Auth ceremony. |

Reuse in #2 to #4 still requires the request conditions: `prompt=login`, an exceeded `max_age`, an
unmet requested `acr`, or an unusable root sends the browser through the Auth ceremony as today.

## Item 2 verification

The interactive authorization path reuses only a usable same-realm Visa root when `prompt` is
omitted, the request is an authentication intent for a registered client, and the client's scope
requirements are allowed. `prompt=login`, exceeded `max_age`, step-up claims, and unusable roots
continue through Auth; there is no silent fallback. `prompt=none` behavior remains unchanged.
Regression tests cover interactive reuse, fallback boundaries, silent behavior, and a cross-site
hidden-root result continuation.

## Still open

- Where the final logout confirmation and Cancel live, and what Visa does when a hinted logout
  arrives without a visible session (currently `403`):
  [`2026-12-01-rp-initiated-logout-confirmation-placement.md`](2026-12-01-rp-initiated-logout-confirmation-placement.md).
- A browser that lost its Visa cookie while the root is still active cannot reuse it; the next
  sign-in creates another root and the old one remains until expiry or a stop (root hygiene and
  the concurrent session limit).
- Base back-channel logout is single-attempt (`OpOutboxDispatchJob::SINGLE_ATTEMPT_CLIENTS`).
