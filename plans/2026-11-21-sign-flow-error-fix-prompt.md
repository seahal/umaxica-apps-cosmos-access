# Sign-In / Sign-Up Errors Seen in Development — Fix Prompt (2026-11-21)

From the owner's manual sign-in and sign-up session on 2026-11-21, read from
`log/development.access.jsonl` and `log/development.log` in Access and Governance. Hand the prompt
below to Codex.

## Prompt

```text
Fix the errors the owner hit while signing in and signing up in development, in
umaxica-apps-cosmos-governance and umaxica-apps-cosmos-access. Keep the architecture. Follow each
repository's AGENTS.md. One item at a time; reproduce first, then fix, then verify in a browser;
commit each; do not push. Preserve unrelated uncommitted work. Record each reproduction and fix in
evidence/ (no tokens, cookies or personal data). If an item needs an owner decision, record it in
docs/backlog and move on.

1. [Governance] Signed-in Base pages get 503 from the preference API (highest priority).
   Observed: /api/v0/preferences/cookie and /api/v0/preferences/theme answer 503 on every page
   once the user is signed in. Event: browser_rp.dependency.failed stage=access_state
   detail=AccessOpDataUnavailableError.
   Likely cause: BrowserRpAuthentication#resolve_browser_rp_access_cookie raises
   AccessOpDataUnavailableError when the controller is not treated as a Base RP cell process
   (base_rp_cell_process? false) and the RP session cookie is present — the leftover shared-role
   branch (WU-A8). Confirm which controllers take that branch (preference APIs, and any others),
   make them resolve through the Base RP cell path like other Base App/Org controllers, and remove
   the dead shared-role branch if nothing else needs it. Test anonymous, signed-in App, signed-in
   Org, stopped session; verify in a browser that preferences load after sign-in.

2. [Access] Visa session-limit resolution: CSP form-action blocks the continue POST.
   Observed: on https://visa.umaxica.app/sign/in/resolution a form-action violation with policy
   "form-action 'self'". The POST answers 303 to another host; browsers apply form-action to the
   redirect. Give this page the same form-action allowance the other ceremony pages use (Jump
   hosts and the registered RP return origins as appropriate), without widening other directives.
   Verify in Chromium and Firefox that continue and cancel both complete.

3. [Access] Toggle answers a bare 400 after the user only opened a method page.
   Observed: /sign/in/email/new and /sign/in/secret/new opened, back to /sign/in, POST /sign/toggle
   -> 400. Auth::App::Sign::TogglesController refuses when session keys for email sign-in,
   email registration or the WebAuthn challenge exist, or progressed? is true. Opening a page must
   not count as starting a method: count a method as started only after a challenge is issued, a
   code is sent or a provider redirect happens. When toggle is refused, show a plain explanation
   with a link back to start again (DESIGN.md; no internals in the copy) instead of a bare 400.
   Keep D06: no toggle after real progress, none for prompt=login -> sign up.

4. [Access + Governance] Starting a new sign-in: ceremony binding confirmation answered 503.
   Observed: /ceremony_bindings/<ref>/confirmation 302 then 503, then /sign/in 400.
   BaseFapiVisaConfirmation answers 503 only on GovernanceLookupUnavailableError or a lost DB
   connection. Find which one occurred (correlate with item 1's Governance failures), fix the
   cause if it is a defect, and make the user-facing result explain how to start again. Record the
   Governance coupling in docs/backlog/2026-11-20-global-scale-authentication.md item 3.

5. [Governance] /groups answered 503 after about 2 seconds once.
   Reproduce; identify the dependency or timeout; fix or record.

6. [Infra note, no code] Cloudflare Zaraz injects /cdn-cgi/zaraz/s.js and an inline style into
   Auth, Visa and Base pages; CSP blocks both on every page. Write a short runbook entry asking to
   disable Zaraz (and Rocket Loader or similar page injection) on the Auth, Visa and Base hosts.
   Do not loosen CSP to allow them.

Expected and not to fix: 404 for /sign/in/limitation, /sign/up/guard/telephone, /sign/up/sentry
(removed in the cleanup); 404 for /cdn-cgi/speculation; 422 for wrong OTP or form input.

For every item: tests for success, refusal and boundaries; scoped bin/rubocop; affected tests;
browser verification at phone, tablet and desktop widths where a screen changes. Report per item:
cause, fix, commits, tests and browser checks, open questions.
```
