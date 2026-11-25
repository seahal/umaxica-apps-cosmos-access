# Codex Handoff — Access and Governance (2026-11-20)

Claude is unavailable for a while; Codex guides the implementation in `umaxica-apps-cosmos-access`
and `umaxica-apps-cosmos-governance` until the owner resumes the discussion. This file is the entry
point; it orders the work and names the documents that hold every decision. Repository prose is
English; talk to the owner in Japanese.

## Prompt

```text
You are guiding implementation in two repositories: umaxica-apps-cosmos-access (Visa OP and Auth)
and umaxica-apps-cosmos-governance (Base RP and identity data). Keep the current architecture and
reshape both in place until they satisfy OAuth 2.0, FAPI 2.0 Security Profile Final and OpenID
Connect 1.0. Do not push. Preserve unrelated uncommitted work in both worktrees. Follow each
repository's AGENTS.md and the rules it routes to before editing.

Read, in this order:
1. access adr/standards-only-op-and-library-based-rps.md  (direction: standards-only OP,
   library-based RPs, umaxica-apps-mock-oidc with openid-client as reference RP)
2. access plans/2026-11-20-fapi-conformance-work-orders.md  (shared contract C1-C8 and the
   per-repository prompts; governance has a copy in plans/2026-11-20-fapi-conformance-work-order.md)
3. access plans/2026-11-20-fapi-oidc-conformance-gap-review.md  (findings A1-A8, G1-G3 and all
   owner decisions, including the sections appended after the work orders were written)

Decisions made after the work orders were written (apply them; they are in document 3):
- A3 detail: refresh tokens of confidential clients are bound by client authentication, not the
  original dpop_jkt (RFC 9449 section 5). Remove that pin in validate_refresh_dpop_proof; a refresh
  still needs a valid DPoP proof and the new access token is bound to its key.
- Keep the optional DPoP check on the Visa browser session unchanged (future use).
- No public clients (A7).
- PAR only for every client; step-up moves to PAR (A4/A5).
- Visa tokens stay on the RP server; browsers and apps get only the RP's own session cookie.

Additional Access item (not in the work orders):
- Add RFC 8414 authorization server metadata at /.well-known/oauth-authorization-server for App and
  Org, built from the same source as app/values/oidc_discovery_document.rb (OP configuration only;
  omit OIDC-only members). FAPI 5.3.2.1-1.

Work order: follow "Order and coordination" in document 2. Access A1 with Governance G3 first, then
Access A8 with Governance G2, then the rest; Governance G1 may go first.

Verification per item: tests for success, refusal and boundaries as listed in the prompts; run
bin/rubocop and the affected tests; when a flow is reachable, sign in with
umaxica-apps-mock-oidc (openid-client) against Visa. Report pre-existing failures separately.

Pending — do not implement, do not decide (owner will discuss later):
- Visa logout screens and Back-Channel Logout delivery: access plans/2026-11-20-visa-sign-out-handoff.md
  and docs/backlog/2026-11-20-visa-logout-screens.md (W1-W4 go criteria).
- Consent screen: access docs/backlog/2026-11-20-visa-consent-screen.md
- Avatar selection and sub: access docs/backlog/2026-11-20-avatar-selection-and-subject.md
- Sign-up to sign-in transition: access docs/backlog/2026-11-20-sign-up-to-sign-in-transition.md
- Shared Ruby FAPI RP client and Press/Sphere migration: access docs/backlog/2026-11-20-shared-fapi-rp-client.md
- Redundancy and SLO for Access (owner still considering).
- Staging and the conformance-suite run (owner defines staging).

Already done today (do not redo): Auth screens redesign (views only), DESIGN.md phone-first layout
and spacing scale, sign-out ADR amendment (accepted 2026-11-20), JWT key rotation runbooks rewritten
for a maintenance window in both repositories.

When a decision is needed that these documents do not cover, stop that item, record the question
in the relevant backlog file, and continue with independent work. Report at the end: per item what
changed, tests run with results, what is left and why.
```
