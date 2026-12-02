# RP-initiated logout: where the final confirmation and Cancel live

Status: Backlog; open for the owner's decision (recorded 2026-12-01, the owner is considering it).
No implementation change is authorized by this entry. Owner: Access (Visa App) with the relying
parties (Base, Core). Related:
[`2026-11-28-visa-op-session-invisible-on-cross-site-entry.md`](2026-11-28-visa-op-session-invisible-on-cross-site-entry.md),
[`2026-11-21-base-local-sign-out-after-visa-refusal.md`](2026-11-21-base-local-sign-out-after-visa-refusal.md),
[`2026-10-26-rp-grant-alive-after-cancelled-op-logout.md`](2026-10-26-rp-grant-alive-after-cancelled-op-logout.md),
`plans/backlog/2026-12-01-oidc-logout-unbound-and-cancel-disappearance.md`,
`adr/session-token-hardening-baseline.md`, `docs/security/logout-session-management.md`.

## Question

Should Visa keep a Cancel button on its logout confirmation page, or should Cancel move to each
relying party (RP), with Visa keeping only a confirm-and-log-out step?

## Proposal under consideration

1. RP: the logout button opens an RP confirmation page that owns Cancel. Confirming is a
   CSRF-protected POST in which the RP ends its own session (cookies and server-side session) and
   then redirects to Visa `GET /oidc/logout` with `id_token_hint`.
2. Visa `GET /oidc/logout`: validates the request and renders a confirmation page with a single
   log-out button and no Cancel. GET stays read-only.
3. Visa `POST /oidc/logout/confirmation`: if the hint matches the browser's current Visa session,
   stop it and notify every RP, then redirect to the registered `post_logout_redirect_uri`. If no
   Visa session is visible, make no authority change and redirect back instead of refusing with
   `403`. A hint alone never stops anything, because an ID Token is not proof that this browser
   belongs to its subject.
4. RP return page (`post_logout_redirect_uri`): display only, no state change.

If the user abandons the Visa page, the RP is already signed out and Visa is still signed in (Visa
true, RP false). After interactive authorization reuses an eligible Visa session (single sign-on,
decided on 2026-12-01), the next RP sign-in succeeds instead of dead-ending.

## Standards check (OpenID Connect RP-Initiated Logout 1.0, read 2026-12-01)

- Section 2: the OP SHOULD ask the End-User whether to log out of the OP; it MUST ask when no
  `id_token_hint` was provided or the ID Token does not belong to the current OP session with the
  RP. Visa often cannot see its session on a cross-site GET (`SameSite=Strict`), so it cannot prove
  the match at GET and keeps a confirmation step.
- Section 2: declining logout at the OP has no normative rule; a Cancel button at the OP is not
  required.
- Section 2: whether the RP logs out locally before redirecting to the OP is up to the RP. The
  spec notes that waiting for the OP's notification risks a lost notification.
- Section 4: giving the End-User the chance to log out has security benefits, especially in kiosk
  scenarios.
- FAPI 2.0 has no logout requirements.

## Interactions to resolve

- The App logout fix in progress (read-only root binding at GET) partly aimed at showing Cancel
  consistently. The read-only binding still supports the POST check if Cancel is removed.
- Base and Core logout implementations live outside this repository; their current order (local
  logout before or after the Visa redirect) is unverified.
- ORG has its own gap: [`2026-12-01-visa-org-logout-without-option-b.md`](2026-12-01-visa-org-logout-without-option-b.md).

## Decision needed

Remove Visa Cancel and move it to the RP as above, or keep Visa Cancel. Record the outcome in
`adr/session-token-hardening-baseline.md` and the logout security documents.
