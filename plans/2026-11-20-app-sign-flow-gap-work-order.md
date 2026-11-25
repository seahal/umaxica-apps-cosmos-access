# App Sign Up / Sign In / Sign Out Gaps — Codex Work Order (2026-11-20)

Owner focus (2026-11-20): sign-up, sign-in and sign-out for the **App** realm only. Two-step (the
`ADVANCED` passkey second step, `/sign/in/challenge`) and every Org item wait. Do not push. Preserve
unrelated uncommitted work. Follow AGENTS.md and the rules it routes to.

Reference for porting: the legacy implementation in `../umaxica-apps-cosmos-access-legacy` and the
last Access tree before the removal, `f84c87b060876a25994e30e9274420d9067f1367`. Port behaviour, not
old names: use `adr/sign-flow-terminology.md` (ingress, availability, eligibility, requirements, and
the 2026-11-20 amendment: **toggle** for sign in <-> sign up, **avatar selection** for choosing an
avatar). Pre-split URLs stay as they are unless the owner says otherwise; only code names change.
Exception (owner, 2026-11-20): `/sign/switch` becomes `/sign/toggle` and Visa's `/oidc/switch`
becomes `/oidc/toggle`, with no alias.

Already done by the owner session (do not redo): concurrent session limits raised to App 3 (4) and
Org 2 (3) in `ClientToken` / `OperatorToken` (uncommitted at the time of writing; commit it with
item 1 if still uncommitted).

## Prompt

```text
Close the App sign-up, sign-in and sign-out gaps listed below in umaxica-apps-cosmos-access
(and Governance only where an item says so). Keep the current architecture, ERB-only screens with
the shared Auth parts and DESIGN.md, server-side checks before any session issuance, and the
2026-11-19 decision that sign-up returns to a separate sign-in. Commit per item; do not push.

1. Session-limit resolution (highest priority).
   Today, when a subject is at ClientToken::MAX_TOTAL_SESSIONS_PER_USER, the root insert fails and
   Visa::App::OidcAuthorizationResultFinalizer raises Refused ("root session or grant could not be
   created"); the user sees a refusal with no way forward. Restore the legacy resolution flow
   (legacy visa/app/sign/in/limitations_controller.rb, SessionLimitGate,
   session_limit_resolution_transactionable) on the current models that still exist
   (ClientSessionLimitResolutionTransaction/State, ClientSignInFlow SESSION_LIMIT_PENDING): show
   the user's active sessions (device, last use; no tokens or identifiers), let them end one or more,
   then continue the same authorization and issue the code. Cancel returns access_denied through the
   existing cancellation path. The chosen sessions are stopped through the normal Visa stop
   (OpAuthorityStopCommitter) so their RPs are notified as for any stop. Fail closed on stale,
   replayed or cross-browser resolution. Update the state diagram and
   docs/mermaid/idp-state-machine-transition-inventory.md in the same change.
   Also note in docs/backlog: the limit is enforced only by the model validation (there is no
   database trigger), so two simultaneous root creations can exceed it; propose a fix (row lock on
   the subject or a database constraint) without implementing it.

2. Telephone sign-up completion.
   /sign/up/guard/telephone (ingress) answers unavailable_ceremonies, while email, Google and Apple
   have registration-answer controllers. Wire telephone the same way
   (Governance answer verified against the admitted Auth ceremony; telephone still requires a
   passkey per adr/sign-up-finalization-in-auth.md), then return to ordinary sign-in like email.
   Verify in a browser with a test number.

3. Toggle (sign in <-> sign up) on the first screen.
   /sign/switch answers unavailable_ceremonies; the screens currently use plain links, which may be
   refused by admission. Restore the user-initiated intent change per D06
   (adr/sign-in-first-and-sign-up-handoff.md): only from the initial selection page, through Base for
   a fresh admission, never after the flow progressed, not for prompt=login -> sign up. Name the code
   Toggle (controller, partial: rename app/views/auth/app/sign/_mode_switch.html.erb to
   _sign_toggle.html.erb). Routes: /sign/switch -> /sign/toggle and Visa /oidc/switch ->
   /oidc/toggle (owner exception to URL preservation, 2026-11-20); remove the old paths, no alias.

4. Requirements (formerly checkpoint), /sign/in/check.
   Determine which legacy checkpoint checks (for example a suspended or restricted account, required
   steps before a session) are already enforced elsewhere in the current sign-in (Governance
   eligibility lookup, finalizer checks). Restore only what is missing, under the name
   requirements. Report the mapping.

5. Sign-in ingress, /sign/in/sentry.
   Determine whether any entry still reaches /sign/in/sentry. If the current Visa -> Auth handoff
   uses another entry, remove the dead route; otherwise restore it as ingress. Report which.

6. /web/v0/in/email/otp.
   Remove the route and anything only it uses (owner, 2026-11-20: unused; JavaScript is kept to a
   minimum and email OTP sign-in works through ERB forms at /sign/in/email).

7. Per-method availability switches.
   FeatureFlags::AUTH_PATH_AVAILABILITY registers 12 switches that nothing reads. Wire the App ones
   (sign_in_available_app_{passkey,email_otp,secret,google,apple},
   sign_up_available_app_{email,telephone,google,apple}, sign_out_available_app) at the entry points
   and the in-progress steps listed in docs/backlog/2026-11-20-auth-visa-flipper-coverage.md
   (OTP resend and verify, passkey verification, provider callbacks), hiding the choice and refusing
   new work when OFF. FQDN switches keep exempting /health (owner, 2026-11-20): one Access process
   serves several FQDNs, so a 503 on /health would make CDN, load balancer or EKS checks drop the
   process and stop hosts that were not switched off. Fix the flag description in
   app/values/feature_flags.rb to say health probes are unaffected; the code stays.

8. Sign-out result pages.
   Visa's stop-failure, indeterminate and already-signed-out results become render plain:
   responses (DESIGN.md; docs/backlog/2026-11-20-visa-logout-screens.md D9). Leave the confirmation
   and completion screens (W1) for later.

Tests for every item: success, refusal and boundaries (limit just below, at and above with the new
values; stale or replayed resolution; toggle before and after progress; flags ON/OFF/unset).
Run bin/rubocop, bundle exec erb_lint on touched views, and the affected tests; report pre-existing
failures separately. Check each screen in a browser at phone, tablet and desktop widths.

Out of scope: two-step / challenge, Org, avatar selection, consent, sign-up -> sign-in automation,
Back-Channel Logout delivery, FAPI conformance items (separate work orders).

Report per item: what changed, tests and browser checks with results, anything left and why.
```
