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

## Update 2026-11-30: cause identified and follow-up proposed

### Observed cause

- On 2026-11-30 App sign-in (17:14) and Base App Step-Up (17:28) both refused the same browser
  credential with `credential_refused`. The Governance (Cockpit) development log showed
  `credential_lookup` querying `client_passkeys` by that `webauthn_id`, with no
  `credential_commit` afterwards.
- The Governance development database has no row for that credential id. The browser still held
  passkeys from before a development database reset, and it offered one because Access sends no
  `allowCredentials`. A passkey registered on the same day signed in successfully at 17:40.
- This is a stale-authenticator case, not a verifier regression. The refusal reason inside
  `ClientAuthPasskeyAuthenticator` (`credential_lookup`) is not logged; `refuse_passkey_result`
  logs only `credential_refused`, so the cause required reading the Governance log and database.

### Proposed follow-up (not authorized)

Use the WebAuthn Signal API so the browser hides or removes credentials that the server does not
know, instead of filtering on the Rails side with `allowCredentials`. Firefox support is expected
later; call the API only after feature detection.

1. **Governance contract.** `credential_lookup` currently answers `not_active` for every refusal:
   unknown credential, inactive or discarded passkey, user not allowed to sign in, receipt replay
   and expiry (`ClientAuthenticationProofCommitter.lookup!` in Cockpit). Add a distinct `unknown`
   result only for "no passkey with this id" or a deleted passkey. Signalling on `not_active` is
   unsafe because a browser deletes the credential, which would remove passkeys of users who are
   only temporarily blocked.
2. **Access verifier.** Accept `unknown` in `ClientAuthApiResponseVerifier` for `credential_lookup`
   and return reason `unknown_credential` from `ClientAuthPasskeyAuthenticator`. Log the internal
   refusal reason in `auth.passkey.refused` as a fixed code.
3. **Browser signal.** On App sign-in and Base App Step-Up refusal with `unknown_credential`, render
   the rpId and the presented credential id as data attributes on the refusal page. A surface-local
   Propshaft module calls `PublicKeyCredential.signalUnknownCredential({ rpId, credentialId })`
   when the method exists. No inline script. The credential id is the one this browser just
   presented, so the response reveals only that the id is unregistered, not which account owns it.
4. **Later option.** After a successful sign-in or on the passkey settings page, call
   `PublicKeyCredential.signalAllAcceptedCredentials` with the user's accepted ids to clear older
   stale credentials in one step.

Verification when selected: Cockpit tests for `unknown` versus `not_active`; Access verifier and
authenticator tests for each result; a request test that the refusal page carries the data
attributes only for `unknown_credential`; a JavaScript unit test for feature detection.
