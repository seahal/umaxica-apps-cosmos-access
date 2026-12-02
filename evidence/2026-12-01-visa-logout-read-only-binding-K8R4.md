# Visa APP read-only logout binding verification

HEAD was `77701492ce349917d961d744925643fc428fc4b0`. Checks used uncommitted
changes to `OpBrowserSessionRequest`, `SignDbscRegistrationEndpoint`, `SignOidcLogout`
and `test/integration/oidc_logout_unbound_retry_test.rb` in a working tree containing
unrelated changes. The logout guides, sign-out checklist, transition inventory and
backlog record the current behavior. The logout Mermaid diagram was already deleted
in the working tree. Its transition inventory was updated while preserving that deletion.

- `direnv exec . bin/rails test test/integration/oidc_logout_unbound_retry_test.rb`
  passed with 11 tests and 155 assertions. It covered read-only refresh binding and
  Cancel, the same-POST successor stop, refusal after an independent rotation,
  rejected refresh credentials, valid same-RP hint replacement, stale nonce refusal
  and unchanged pending state for conflicting bindings.
- `direnv exec . bin/rails test` with that file plus
  `test/integration/op_existing_session_logout_test.rb`,
  `test/integration/oidc_logout_realm_acceptance_test.rb`,
  `test/integration/oidc_current_device_logout_test.rb`,
  `test/controllers/dbsc_controller_test.rb` and
  `test/controllers/op_browser_session_request_test.rb` ran 128 tests with zero assertion
  failures and 117 fixture-load errors on the pre-existing
  `fk_op_app_grants_on_device_session_id` constraint. The existing integration and
  controller cases blocked by fixture loading remain unverified.
- `direnv exec . bin/rubocop` on the three changed concerns and the changed integration
  test passed. `git diff --check` passed.
- The retained access log confirms the historical 403s. It omits the protocol parameters
  and pending binding, so it cannot identify the exact condition that rejected those
  requests. The previous predicate's hint SID and subject equality check would reject
  the otherwise valid changed-hint case covered by the new test.
- Rails integration tests send the supplied cookies regardless of SameSite. Firefox
  and Chromium navigation and cookie behavior remain unverified.
