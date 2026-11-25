# Session-Limit Resolution Blocks Sign-In — Fix Prompt (2026-11-21)

Observed by the owner on 2026-11-21 at https://www.umaxica.app/?ri=jp: passkey verification
succeeded, Visa answered Base's callback with `error=access_denied`, and every retry failed the
same way. Read-only diagnosis in the development database: the subject had 3 active App roots
(the App limit `ClientToken::MAX_SESSIONS_PER_USER` is 3) and one `ClientOidcSessionResolution`
row in status `pending` from an earlier, unfinished attempt. `Visa::App::OidcAuthorizationResultFinalizer#admit_resolution!`
raises `Refused, "a sign-in is already waiting"` while such a row exists, so the resolution screen
never appears and every new sign-in is refused until the old row expires. No refusal reason is
logged. Hand the prompt below to Codex in Access (item 4 touches Governance).

## Prompt

```text
Fix the session-limit resolution lockout in umaxica-apps-cosmos-access (and the Base message in
umaxica-apps-cosmos-governance, item 4). Keep the architecture. Follow AGENTS.md and the rules it
routes to (session issuance, lifecycle transition writers, fail-fast, testing, mermaid inventory).
One item at a time; reproduce, fix, test, verify in a browser; commit each; do not push. Preserve
unrelated uncommitted work. Record reproduction and results in evidence/ without tokens, cookies,
subject identifiers or personal data.

Reproduce first: a subject at the App limit (3 active roots) starts sign-in, reaches the
resolution screen and abandons it; a second sign-in by the same subject in the same or another
browser gets access_denied until the first resolution expires.

1. A new verified sign-in must not be blocked by an abandoned pending resolution.
   In Visa::App::OidcAuthorizationResultFinalizer#admit_resolution!, when the same subject arrives
   with a newly verified authorization while an older resolution is pending, supersede the older
   one instead of refusing: mark it with a terminal status (add one, for example "superseded",
   if the status set lacks it), invalidate its authorization so its screen can no longer stop
   sessions or issue a code, and admit the new resolution. Do it under the same locks as today so
   two concurrent arrivals cannot both admit. A stale tab of the superseded resolution must get a
   clear "this sign-in was replaced, start again" result, never a stop or a code.
   Keep every other refusal as it is. Update docs/mermaid (diagram and transition inventory) for
   the new transition in the same change.

2. Log every refusal with a reason code.
   OidcAuthorizationResultFinalizer has 20+ `raise Refused, "..."` sites and none is logged.
   Give each a stable reason code (for example session_limit_waiting, resolution_expired,
   binding_realm_mismatch, browser_session_inactive) and log one structured event per refusal
   (JitLogEvent, for example visa.oidc.result.refused) with realm, reason code and transaction
   reference digest only — no subject, token, cookie or personal data
   (adr/application-logging-boundary.md). Tests assert the code for representative refusals.

3. The resolution page and Visa's refusal must tell the user what to do.
   When the limit is the reason, the user must reach the resolution screen (item 1) rather than an
   access_denied. For the remaining refusals that end in access_denied, keep the OAuth error to the
   RP standard (access_denied plus error_description only if it reveals nothing internal).

4. [Governance] Base's /sign/interruption after access_denied shows a plain explanation and a
   "sign in again" action (DESIGN.md: no internals in the copy). Verify in a browser.

5. Development hygiene: report why development sign-ins leave active roots behind (do sign-outs
   stop the Visa root, or only the Base session?). Do not change behaviour; record the finding in
   docs/backlog.

Tests for every item: success, refusal and boundaries — subject below, at and above the limit;
abandoned then new sign-in (same browser, other browser); concurrent arrivals; stale tab of a
superseded resolution; expired resolution. Scoped bin/rubocop; affected tests; browser check of
the full flow (sign-in at the limit, abandon, sign-in again, resolve, land on Base) at phone,
tablet and desktop widths. Report per item: cause, fix, commits, tests, browser result, open
questions.
```

## Immediate workaround

Wait until the pending resolution expires (its `expires_at` was about a minute after the failure),
sign in again, and end one of the existing sessions on the resolution screen.
