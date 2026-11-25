# Sign Up / Sign In / Sign Out — Gaps, Problems and Removals (2026-11-21)

From the owner-requested recheck of Access and Governance on 2026-11-21 (route tables and code at
Access `a63803c17`, Governance `a77586e5a`). App realm first; Org only where stated. Hand the prompt
below to Codex.

## Prompt

```text
Clean up sign-up, sign-in and sign-out in umaxica-apps-cosmos-access and
umaxica-apps-cosmos-governance. Keep the architecture. Follow each repository's AGENTS.md and the
rules it routes to. One item at a time per repository; commit each with a message that says why;
do not push. Preserve unrelated uncommitted work. Decisions you need: stop that item, record the
question in docs/backlog, continue with the next item.

Read first: access adr/standards-only-op-and-library-based-rps.md (working principles),
access adr/first-party-sign-out-op-commit-and-backchannel-logout-for-separated-rp-stores.md
(amendment 2026-11-20, D1-D10), access adr/sign-flow-terminology.md (Toggle amendment),
access plans/2026-11-20-fapi-conformance-work-orders.md, governance
plans/2026-11-20-periodic-refresh-instead-of-introspection.md.

A. Problems (contradict accepted decisions) — do first

A1. [Governance] Base still renders its own sign-out confirmation.
    GET /sign/out/edit (base/app/sign_outs#edit, base/org/sign_outs#edit) renders
    BaseSignOutDestination#sign_out_edit_page with a confirm description and form. Decision D1:
    the only confirmation is at Visa; first-party RPs do not confirm; the sign-out control is a
    CSRF-protected POST that launches to Visa. Remove the RP confirmation page and its route
    (and the /sign/out/new redirect to it), keep the header POST, keep the completion page.
    Check that no link or redirect still targets /sign/out/edit. App and Org.

A2. [Access] /social/failure answers 503 (auth/app/unavailable_ceremonies#show).
    Determine whether any App Google/Apple flow (custom OAuth in lib/ or OmniAuth) can still
    redirect there on provider error or user cancel. If yes, route failures to the existing
    social failure handling (SocialOmniauthCallbackFlow) with a plain-text or ERB result per
    DESIGN.md; if no caller exists, remove the route. Test a provider error and a cancel.

B. Missing or incomplete

B1. [Governance] Switch Base liveness to periodic refresh (second half of the periodic-refresh
    plan): check only when a request arrives after the deadline; 200 extends within caps;
    invalid_grant ends only that session; 5xx/timeout never extends; use_dpop_nonce retries once;
    sessions without a stored refresh token keep their deadline then re-sign-in. First verify
    with the real Base App and Org registrations. session_status stays only for logout outcomes.

B2. [Access] A4/A5: remove the non-PAR authorization path for every client
    (oidc_authorization_start.rb still enforces PAR only for Base); the PAR path including
    silent authorization serves every registered first-party RP. Remove Org /sign/in/sentry and
    authorization_sentry_url with it (its only caller is the non-PAR branch).

B3. [Access + mock] Run umaxica-apps-mock-oidc (openid-client, unpatched) against Visa App:
    sign-in, refresh, sign-out. Record every workaround in evidence/ and fix the cause in Visa.

B4. [Access + Governance] End-to-end sign-out in a browser for App and Org after A1: header
    POST -> Visa confirmation (named RP when the hint verifies) -> completion; cancel returns to
    the starting page and leaves every session signed in. Record in evidence/.

C. Remove (dead or superseded; routes currently answer unavailable_ceremonies)

C1. [Access] /sign/in/limitation (GET/POST/PATCH/DELETE): superseded by session-limit resolution
    inside Visa. Remove routes and any code only they use.
C2. [Access] /sign/up/guard/telephone: telephone completion uses the signed Governance API
    (owner-approved 2026-11-20). Remove.
C3. [Access] /sign/up/sentry: sign-up enters through PAR. Remove unless a trace finds a caller
    (then record it and ask).
C4. [Access] /sign/up/check/telephone/secret (GET/POST/PATCH/DELETE): legacy "set a Secret
    during telephone sign-up". Do NOT remove yet: write the question "keep, rebuild or remove"
    into docs/backlog with what the legacy step did, and continue.

Keep (out of scope, still unavailable on purpose): /sign/in/challenge and /challenge/passkey
(two-step), /settings/*, /verification/* (settings and step-up), Org-only items.

D. Already approved but check

D1. [Access + Governance] Toggle (bf017d5cc, a77586e5a) was implemented although the work order
    asked for design only. Do not change it; write a short design note into
    docs/backlog/2026-11-20-app-sign-toggle-admission.md describing what was built and its
    refusal rules (initial page only, not after progress, not prompt=login -> sign up) so the
    owner can review it.

For every item: tests for success, refusal and boundaries; scoped bin/rubocop; bundle exec
erb_lint for touched views; affected tests; browser checks for changed flows recorded in
evidence/ (phone, tablet, desktop widths where screens change). Separate pre-existing failures
from new ones. Report per item: commits, tests and browser checks with results, open questions.
```
