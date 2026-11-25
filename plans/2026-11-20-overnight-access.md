# Overnight Run — Access (2026-11-20)

The owner is asleep. Work through the steps below in order, in this repository only. Do not push.
Preserve unrelated uncommitted work. Follow AGENTS.md and the rules it routes to. Commit each item
separately with a message that says why.

## Prompt

```text
Work in umaxica-apps-cosmos-access. Run the steps in order; finish, test and commit one before
starting the next. Never work on two steps at once (several of them touch the same files).

Step 0 — Introspection.
  RFC 7662 introspection (session_status Phase 2a) was committed in 5875658e3 before the owner
  cancelled it. Do not extend it and do not wire Base to it; Base liveness moves to periodic refresh.
  Do not remove it either; the owner decides later. If uncommitted introspection changes remain,
  leave them uncommitted and list them in the report.

Step 1 — App gap items 1, 2 and 8 from plans/2026-11-20-app-sign-flow-gap-work-order.md:
  session-limit resolution (highest priority), telephone sign-up completion, plain-text Visa
  sign-out results. The session limits are already raised to App 3 (4) / Org 2 (3).

Step 2 — FAPI items from plans/2026-11-20-fapi-conformance-work-orders.md (Part 2), in this order:
  A1 (client assertion: no custom typ claim, aud string only), A8 (DPoP mandatory; no Bearer), A3
  (no OAuth refresh rotation; refresh needs client auth + DPoP; remove the dpop_jkt pin; the browser
  cookie refresh keeps its rotation). Add the test "a refresh after the Visa root is stopped is
  refused with invalid_grant" for App and Org; Governance's periodic refresh depends on it.
  Coordinate A1 with Governance G3: the Governance run changes its assertion in the same night;
  if Base sign-in breaks between the two, record it in the report rather than adding compatibility.

Step 3 — App gap items 3, 4, 5, 6 from the gap work order:
  Toggle (routes /sign/toggle and /oidc/toggle, old switch paths removed, no alias), requirements
  (map legacy checkpoint checks, restore only what is missing), ingress for /sign/in/sentry (remove
  if dead, otherwise restore under the new name), remove /web/v0/in/email/otp.
  Also fix the FQDN flag description in app/values/feature_flags.rb: health probes are unaffected
  (the code stays).

Do not start tonight: gap item 7 (wiring per-method Flipper switches), A4/A5/A7/RFC 8414 and the
other FAPI items, anything Org-only, two-step, consent, avatar selection, Visa logout screens (W1),
Back-Channel Logout.

For every step: tests for success, refusal and boundaries; bin/rubocop; bundle exec erb_lint on
touched views; the affected tests; a browser check at phone, tablet and desktop widths for any
screen you change. Separate pre-existing failures from new ones. If a decision is needed that the
documents do not cover, stop that step, write the question into the matching docs/backlog file, and
move to the next step.

Morning report (write it to evidence/ as well): per step what changed, commits, tests and browser
checks with results, what is left and why, and every question for the owner.
```
