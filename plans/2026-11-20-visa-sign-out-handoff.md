# Visa Sign-Out Redesign — Handoff to Codex (2026-11-20)

The owner continues this discussion with Codex. This file summarises what was discussed and decided
with Claude on 2026-11-20 and states, per workstream, the conditions under which implementation may
be given "go". Decisions and open items live in
[`docs/backlog/2026-11-20-visa-logout-screens.md`](../docs/backlog/2026-11-20-visa-logout-screens.md);
that backlog item is the source of truth if this summary and it disagree.

## Summary of the discussion

### Context

- Auth (App and Org) screens were redesigned on 2026-11-20 (commit `2b7e6da91`, views only). The
  owner then revised the layout rule: the phone layout is the design and keeps the same order,
  grouping and spacing on every width; wider screens only gain free space (content undecided). A
  spacing scale (8 / 24 / 32 / 48px) replaces equal gaps. Recorded in `DESIGN.md` (uncommitted).
  Auth adopts this first; Visa follows after Auth.
- Visa renders browser screens only for OIDC RP-Initiated Logout, the same three on App and Org,
  through the Inertia page `src/pages/visa/{app,org}/oidc/logouts/show.tsx`: (1) logout
  confirmation, (2) completion, (3) result pages (stop failure 500, indeterminate 503, already
  signed out 200).
- Today the user confirms twice: the first-party RP asks, then Visa always asks
  (`handle_oidc_end_session_request` ends in `render_oidc_confirmation_page!` even with a valid
  `id_token_hint`), and the RP clears its own session before launching (D-33 (2)).

### Standards checked (2026-11-20)

- OpenID Connect RP-Initiated Logout 1.0 (Final, 2022-09-12) is the only standard that governs this.
  The OP SHOULD ask whether to log out of the OP; MUST ask when there is no `id_token_hint` or the
  hint does not belong to the current session (section 2; section 6: hint-less requests are a
  denial-of-service risk). Without a hint the OP MUST NOT redirect to `post_logout_redirect_uri`
  unless it can otherwise confirm the target (section 3). RP-side confirmation and the timing of the
  RP's local logout are left to the RP.
- Back-Channel Logout 1.0 (Final with errata 1, 2023-12-15) defines OP-to-RP notification only.
- FAPI 2.0 Security Profile (Final, 2025-02-22) and RFC 9700 do not address logout (RFC 9700 read
  through section 4.10 only).

### Decisions (owner, 2026-11-20)

| #   | Decision                                                                                                                                                                                                                                                                                                                                                                                             |
| --- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| D1  | The final logout confirmation exists only at Visa (OP). First-party RPs do not confirm; their sign-out control is a CSRF-protected POST that launches to Visa.                                                                                                                                                                                                                                       |
| D2  | Visa checks the request comes from an RP: `id_token_hint` issued by Visa, `aud` = requesting client, `sid` matches the current session, `client_id` matches when sent, `post_logout_redirect_uri` registered for that client. `Referer`/`Origin` are not proof. Verified: the confirmation names the RP and may return to it. Not verified: no RP name, logout only on explicit choice, no redirect. |
| D3  | Cancelling at Visa stops the logout everywhere. The RP no longer clears its session before launching; it enforces Visa's verified stop and the bounded status contract in D8.                                                                                                                                                                                                                        |
| D4  | Visa is the first and only authority for sign-out state; nothing outranks it.                                                                                                                                                                                                                                                                                                                        |
| D5  | Cancel returns the user to where they started: the RP stores the current page in its session when sign-out is pressed; with a valid hint Visa returns only through the registered `post_logout_redirect_uri` with `state`, and the RP sends the user to the stored page. No unregistered return URL. Without a valid hint Visa does not redirect.                                                    |
| D6  | Scope is this browser only (`root`); other devices stay signed in. The confirmation says every RP signed in from this browser is signed out.                                                                                                                                                                                                                                                         |
| D7  | RP notification is Back-Channel Logout 1.0 used as the webhook, with `jti` idempotency. Deferred until Base's current implementation is confirmed sound, because Base is the only RP and cross-RP behaviour cannot be verified.                                                                                                                                                                      |
| D8  | One delivery attempt, no retries. Base checks authoritative Visa status. A positive lasts at most 300 seconds from request start. No protected operation is admitted at or after stop + 330 seconds, even during an outage.                                                                                                                                                                          |
| D9  | Visa result pages (screen 3) become `render plain:` responses, consistent with `DESIGN.md`.                                                                                                                                                                                                                                                                                                          |
| D10 | Org follows the same sign-out direction as App.                                                                                                                                                                                                                                                                                                                                                      |

### Still open (see the backlog item, section "Open considerations")

- O1 resolved. Verify stop on return. Show an indeterminate result if Visa cannot confirm it.
- O2. Every stop at Visa must emit back-channel logout (expiry, `credential_change`,
  `administrative`, `identity_stop`, withdrawal, `revoke_others`), and
  `complete_no_hint_logout_without_op_session!` currently redirects without notifying. Decide with
  the back-channel work.
- O3. Native RP (Palm): no back-channel receiver confirmed.
- O4. Other open RP tabs show stale pages until their next request: accept or not.
- O5. Content of the free space beside the column on wide screens (owner is thinking).

## Workstreams and go criteria

Implementation of a workstream may start ("go") only when every box in its "Go when" list is true.
Each workstream also lists what "done" means.

### W1 — Visa screens to ERB in the Access layout (with NI-001)

Go when:

- [ ] Auth has moved to the revised phone-first layout and spacing scale in `DESIGN.md`, and the
      owner has accepted it in a browser (Visa follows Auth).
- [ ] Wording for the confirmation is agreed for both verified and unverified requests (D2, D6), in
      `ja` and `en`.
- [ ] O5 decided, or explicitly left empty for now.

Done when: confirmation and completion are ERB using the shared Auth parts; result pages are
`render plain:` (D9); the Inertia page and its controller paths are removed per NI-001 in
[`docs/backlog/2026-11-19-remove-inertia-rails.md`](../docs/backlog/2026-11-19-remove-inertia-rails.md);
App and Org both covered; behaviour unchanged apart from D9.

### W2 — Confirmation logic at Visa (D1, D2, D5, D6, D10)

Go when:

- [x] The ADR amendment is accepted by the owner (accepted 2026-11-20). Drafted 2026-11-20 as
      "Amendment (2026-11-20)" in
      `adr/first-party-sign-out-op-commit-and-backchannel-logout-for-separated-rp-stores.md` (the
      governing sign-out ADR; it reverses D-33 (2) and the 2026-11-01 D-59 RP-local sign-out), with
      pointers in `adr/logout-ceremony-boundary.md`, `adr/logout-completion-boundary.md` and
      `adr/README.md`.
- [ ] Each D2 check is mapped to existing code (`oidc_logout_hint_grant`, `OidcEndSessionRequest`)
      and any missing check is listed.
- [x] D5 cancellation and return contract accepted. Verify R1–R4 for each realm.

Done when: verified requests name the RP and return to its registered URI; unverified requests show
a neutral confirmation and never redirect; cancel stops everything and returns per D5; tests cover
each D2 check at, and just outside, its boundary, for App and Org.

### W3 — Base as RP: no RP-side confirmation, no early local logout (D1, D3, D5)

Go when:

- [ ] W2 is done (Visa can return a cancelled request).
- [ ] Base's current sign-out implementation is reviewed and confirmed sound by the owner (also the
      precondition for W4).
- [ ] Where Base keeps the ID Token for `id_token_hint`, and for how long, is decided (ADR amendment
      item 8; the 2026-11-01 amendment had removed hint storage from RP cells).

Done when: Base's sign-out is a CSRF-protected POST straight to Visa; Base preserves its session
during confirmation and enforces D8; Base stores and restores the start page on cancel; Base sends
no-store and protects newer login cookies on late returns.

### W4 — Stop notification and bounded Base status checks (D3, D4, D7, D8)

Go when:

- [ ] W3 is done and Base is confirmed sound (D7 deferral lifted by the owner).
- [ ] O2 is decided.
- [ ] Development can deliver logout tokens to first-party RPs, or the owner accepts test-only
      verification
      ([`docs/backlog/2026-10-27-backchannel-logout-unverifiable-in-development.md`](../docs/backlog/2026-10-27-backchannel-logout-unverifiable-in-development.md)).

Done when: every stop cause emits a logout token once (D8) with `jti` idempotency at the RP; the App
and Org AC1–AC4 in the [sign-out design](../docs/backlog/2026-11-20-visa-logout-screens.md) pass;
the accepted gap in
[`docs/backlog/2026-10-26-rp-grant-alive-after-cancelled-op-logout.md`](../docs/backlog/2026-10-26-rp-grant-alive-after-cancelled-op-logout.md)
is closed.

### Not blocked by anything

- Amending the ADRs (input to W2): done, accepted 2026-11-20.
- Mapping D2 checks to code (read-only, input to W2).

## Rules that apply

`AGENTS.md` (Inertia is removal-only; ERB only), `DESIGN.md` (layout, Color Theme, Contrast,
`render plain:` stays plain), the owner's no-push rule for this work, and repository prose in
English.

Implementation task: [Base sign-out prompt](2026-11-20-base-sign-out-implementation-prompt.md).
