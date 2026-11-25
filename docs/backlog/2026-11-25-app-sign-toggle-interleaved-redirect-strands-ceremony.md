# Interleaved sign toggle during multi-hop redirect strands ceremony in 410

Status: Pending. Recorded on 2026-11-25 from development log diagnosis. No code changes made.

## Observed

In `log/development.access.jsonl` (lines 12416–12429) and `log/development.log`:

- `POST /sign/toggle` (`303`) -> `GET /oidc/toggle` (`303`, revoking the old admission binding and
  issuing a new one) -> `GET /ceremony_bindings` (`303`) ->
  `GET /ceremony_bindings/:ref/confirmation` (`302`, then `303` back to `/ceremony_bindings`).
- Before the final `GET /ceremony_bindings` redeemed the new binding, a second `POST /sign/toggle`
  arrived and returned `400 Bad Request` with log event `auth.sign_entry_exit.refused`
  (`reason: "admission_inactive"`).
- Because the old admission was already superseded and the new binding was never redeemed, all
  subsequent `GET /sign/in` and `GET /sign/in/secret/new` requests returned `410 Gone`.

## Likely cause

Double-clicking the toggle button (no client-side disable/guard during the 5-hop Auth <-> Visa
redirect chain) or navigating back mid-redirect, causing a second `POST /sign/toggle` to interrupt
the browser navigation before the final `/ceremony_bindings` redemption runs.

## Next steps

- Verify whether double-clicking the sign-in/sign-up toggle button reliably reproduces this state.
- Decide on mitigation (such as disabling the submit button during toggle navigation or handling
  in-flight toggle redemption safely).

## Context

- Local checkout at diagnosis: `a78de49b62ce2327765fdacb59208c3efc4cbee7` with uncommitted
  working-tree changes.
