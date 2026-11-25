# Next Work Order — Access and Governance (2026-11-21)

Follows the overnight runs of 2026-11-20 (`evidence/2026-11-20-access-sign-flow-overnight-K7R2.md`,
Governance `evidence/2026-11-20-governance-base-fapi-overnight-M8Q3.md`). Target: Milestone 1
(`plans/2026-11-20-milestone-1-standard-interface.md`). Do not push. Preserve unrelated uncommitted
work. Follow each repository's AGENTS.md. One step at a time per repository; commit each.

## Prompt

```text
Continue toward Milestone 1 in umaxica-apps-cosmos-access and umaxica-apps-cosmos-governance.
Run the steps in order. Steps marked [Access] or [Governance] touch only that repository.

Step 1 — End-to-end check first (both repositories, no code change unless it finds a defect).
  Both sides changed overnight (Access A1/A3/A8 and Base refresh enablement b6605615a; Governance
  G1 discovery, G3 assertions, refresh storage). Nothing verified a real cross-repository sign-in.
  In development, sign in to Base App and Base Org through Visa in a browser, then sign out.
  Confirm: discovery is read, the assertion is accepted, DPoP is required and used, the token
  response carries the refresh pair for Base, it is stored encrypted, sign-out completes.
  Then run umaxica-apps-mock-oidc (openid-client) against Visa App: sign-in, refresh, sign-out,
  with the library unpatched. Record every workaround the library needed.
  Write the results to evidence/ in both repositories. Fix any defect found before Step 2.

Step 2 [Governance] — Switch Base liveness to periodic refresh (second half of
  plans/2026-11-20-periodic-refresh-instead-of-introspection.md).
  First verify with the real Base App and Org registrations: refresh issuance at code exchange,
  DPoP at refresh, invalid_grant after a Visa root stop. Then:
  - check only when a request arrives after the confirmation deadline (idle sessions cause no
    load), with the existing coalescing;
  - 200 sets the next deadline within Base's caps; invalid_grant ends only that session;
    5xx/timeout never extends; use_dpop_nonce retries once;
  - sessions without a stored refresh token keep their existing deadline, then re-sign-in;
  - keep session_status only for logout outcome checks.
  Tests per the plan; browser-check sign-in, an idle period past the deadline, a stop at Visa.

Step 3 [Access] — Milestone 1 items from plans/2026-11-20-fapi-conformance-work-orders.md:
  A4/A5: no authorization without PAR for any client; the PAR path including silent
    authorization (prompt=none) serves every registered first-party RP.
  Ingress: retire /sign/in/sentry together with the non-PAR entry, unless Step 3's trace finds a
    remaining PAR caller (then record it and ask the owner).
  A7: remove public-client support.
  RFC 8414: serve /.well-known/oauth-authorization-server for App and Org from the same source as
    OIDC discovery; advertise only what Visa enforces (including the optional introspection
    endpoint from 5875658e3).
  Re-run Step 1's mock-oidc check after each item.

Step 4 [Access + Governance] — Toggle design only.
  docs/backlog/2026-11-20-app-sign-toggle-admission.md needs a Base receiver that issues a fresh
  admission (D06). Write a short design in that backlog file: route on Base, what Base sends to
  Visa (a new PAR with the other intent), how Auth's /sign/toggle hands off, refusal rules (only
  from the initial page, not after progress, not for prompt=login -> sign up). Do not implement;
  the owner approves the design first.

Out of scope: Org-only work, two-step, avatar selection, consent, Flipper wiring, Visa logout
screens (W1), Back-Channel Logout, global-scale work, staging (owner defines it).

For every step: tests for success, refusal and boundaries; scoped bin/rubocop; affected tests;
browser checks for flows you change, recorded in evidence/. Separate pre-existing failures.
Stop a step that needs an owner decision, record the question in docs/backlog, continue.
Report per step: commits, tests and browser checks with results, open questions.
```
