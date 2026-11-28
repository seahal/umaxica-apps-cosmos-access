# Visa sign-in resolution POST returns 400 on root context mismatch

Status: Pending. Recorded on 2026-11-27 from development log and database diagnosis. No code changes
made.

## Observed

In `log/development.access.jsonl` and `log/development.log` (around `2026-11-27T10:04:18Z`):

- Google sign-in succeeded and progressed through `/social/google/callback` -> `/sign/oidc/handoff`
  -> `GET /oidc/result` -> `GET /sign/in/resolution` (`200 OK`).
- Submitting the resolution form (`POST /sign/in/resolution`,
  `Visa::App::Sign::In::ResolutionsController#create`) immediately returned `400 Bad Request`
  (`render_invalid_resolution`).
- Inside `BaseAuthAdmissionCoordinator.validate_result_browser_binding!`
  (`app/services/base_auth_admission_coordinator.rb:135-153`), the transaction rolled back right
  after loading the redeemed `ClientAuthAdmissionBinding` candidates, without reaching the curfew
  `DatabaseClock` check (raising `ActiveRecord::RecordNotFound` -> `Denied`,
  `code: "return_binding_mismatch"`).
- Database and SQL log comparison for the same transaction (`ClientOidcAuthorizationTransaction#19`,
  `ClientAuthAdmissionBinding#37`):
  - `transaction.consumed? == false`, `transaction.base_finalized_at == nil`.
  - `binding.base_token_id == nil`.
  - On `GET /sign/in/resolution` (`200`): `OpBrowserSessionResolver` did not resolve a session
    (`current_session == nil`), so `binding.base_token_id == token&.id` evaluated `nil == nil` ->
    `true`.
  - On `POST /sign/in/resolution` (`400`): `OpBrowserSessionResolver` resolved `ClientToken#5` (via
    `ClientDeviceSession` `jtF617hkj_IW8fH6KjA4P`), so `result_root_context_matches?`
    (`app/services/base_auth_admission_coordinator.rb:1574-1589`) evaluated
    `binding.base_token_id == token&.id` as `nil == 5` -> `false`.

## Hypothesis (unconfirmed)

The browser still held an existing `visa.umaxica.app` session cookie (`ClientToken#5`). Because
cross-site navigations (`www.umaxica.app` -> `/oauth/authorize` and `auth.umaxica.app` ->
`/oidc/result` -> `GET /sign/in/resolution`) did not send that cookie, both binding creation and
`GET /sign/in/resolution` observed `current_session == nil`. When the user submitted the same-origin
form (`POST /sign/in/resolution` on `visa.umaxica.app`), the browser attached the existing Visa
session cookie, causing `base_token_id` (`nil`) to mismatch `current_session.id` (`5`).

## Next steps

- Collect additional reproduction samples before deciding on a fix.
- Add structured, non-disclosing diagnostic logging around `validate_result_browser_binding!` and
  `result_root_context_matches?` (for example, whether `base_browser_digest` matched vs whether
  `result_root_context_matches?` failed, and presence/mismatch of `base_token_id` vs
  `current_session` without logging secrets or cookie values) so future occurrences are directly
  observable.
- Once confirmed, decide whether the fix belongs in `/oauth/authorize/bootstrap` (capturing the
  existing Visa session before creating the binding) or in `result_root_context_matches?` /
  `ResolutionsController`.

## Context

- Local checkout at diagnosis: `d29379d77dd7bae83888f7c098cb3bc9f725ba55` with uncommitted
  working-tree changes.
