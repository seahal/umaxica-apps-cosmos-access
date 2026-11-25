# Visa DBSC verification through the T-5 handoff

HEAD was `fc9edf6d4b7fd577668e3886ed25b2985f93db9c`. Verification used a copy
of the working tree with the uncommitted T-1 through T-4 changes and existing worktree edits.
All database writes used a disposable, network-disabled PostgreSQL 18.7 instance reached through
a dedicated local socket.

- T-2. Visa DBSC, proof-verifier and realm integration tests passed with 99 runs and 696 assertions.
  The requests exercised the registration expiry boundary, cross-purpose and replay denial, and
  renewal refusals for a different key, a different identifier, and a supplied JWK. A refusal kept
  the refresh-token and cookie state intact.
- T-3. DBSC controller, browser-session, CSRF route and CSRF invariant tests passed with 53 runs
  and 479 assertions. App and Org ran with forgery protection enabled. A cross-site renewal probe
  left the nonce and credential state untouched. A same-origin probe received a 403 challenge and
  the signed retry renewed the cookie.
- T-4 and regression. A scoped Rails run covering these paths, the registered callback boundary,
  ignored and failed registration, repeated refresh at the original challenge expiry boundary,
  token exchange, and existing logout behavior passed with 239 runs and 2,136 assertions.
  The sign-in completion tests substitute the admission and finalization dependencies and exercise
  the real controller, DBSC persistence and response. After adding the full-reauthentication
  credential transfer, the affected model and controller tests passed with 49 runs and 570 assertions.
  The separate RP browser flow was not exercised end to end.
- App and Org credential and challenge creation migrations ran down and up through Rails on the
  complete local test schemas. The final foreign-key validation migrations also ran successfully.
  The repository-wide schema drift gate remains open for the differences recorded in T-1.
- RuboCop passed for all 36 affected Ruby files. Scoped `git diff --check` passed.
- Windows TPM registration and renewal remain unverified. Chromium removed the legacy proof
  payload that sent `iat`, while the current Visa verifier requires it. The local proof tests
  use the present Visa claim contract and do not establish Chromium interoperability.
  [Chromium protocol change](https://chromium.googlesource.com/chromium/src/+/05faee9f3db5b47a9108746d1571c111de0013ea%5E%21/)
- The broader run included one existing Org authorization-code test that failed on the missing
  Japanese `operator_step_up_audit_outbox.delivery_state` translation. The same test reproduced
  the same error in a separate copy with the affected DBSC production files restored to their
  HEAD contents. The remaining 239 tests passed in the scoped run.
- HEAD advanced concurrently to `72009faeee9c67eb0c73d704cbfe77223377d6f9` by handoff.
  That commit contains the same split foreign-key migrations used in the final test run.
