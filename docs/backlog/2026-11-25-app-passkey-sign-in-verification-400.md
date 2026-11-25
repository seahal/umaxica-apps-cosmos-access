# App passkey sign-in returns 400 in development

Status: Pending. Investigation deferred on 2026-11-25. Treat this as a possible regression,
not a confirmed one. No code or configuration was changed for this investigation.

## Observed

- In the development environment at `auth.umaxica.app`, the reporter saw HTTP 400 with the
  Japanese UI text “この操作はできません” (“This action is unavailable”) after submitting
  a passkey response for ordinary sign-in.
- `log/development.access.jsonl` showed recent attempts with
  `POST /sign/in/passkey/options` returning 200 and
  `POST /sign/in/passkey/verification` returning 400. It also contained earlier 303
  responses for verification on the App surface.
- Around recent failures, `log/development.log` showed challenge consumption followed by
  `auth.passkey.refused` with reason `credential_refused`. For those logged attempts,
  the request reached credential validation after challenge consumption. The two browser
  request IDs were not found in the searched Rails logs, so those attempts were not
  individually correlated to the report.
- The verification POST is the intended submission endpoint for ordinary sign-in.
  Step-up submits to `POST /verification/passkey` and is outside this report.

## Open question

Access collapses credential lookup, WebAuthn validation, and credential commit refusals
into the same log reason. The specific rejection and any relationship to recent changes
are unconfirmed. When resumed, correlate one development attempt across Access and
Governance to determine whether credential lookup, assertion validation, or commit failed.
Compare the affected behavior with a known-good revision before attributing a regression.

The local checkout was at `a78de49b62ce2327765fdacb59208c3efc4cbee7` with uncommitted
changes during review. The running revision was not independently verified. No new
reproduction or tests were run.
