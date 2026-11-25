# Visa and Base logout regression checks

Access HEAD was `e770059e8fc5e9fc32462c14d2933585c05e9aa5`. Governance HEAD was
`bbd6a43936df8b1ce24154a423e05fbe6e5961ee`. Tests ran on the local test databases with unrelated
development worktree edits on 2026-11-21 JST.

- Access
  `bin/rails test test/integration/oidc_logout_realm_acceptance_test.rb test/integration/oidc_logout_enqueue_failure_test.rb`
  passed with 5 tests and 43 assertions. The tests exercise realm isolation and the existing stop
  behavior across enqueue failures and delivery responses.
- Governance
  `bin/rails test test/integration/base_visa_logout_return_test.rb test/integration/rp_backchannel_logout_receiver_test.rb`
  passed with 9 tests and 108 assertions. The tests exercise verified return outcomes, local
  revocation, realm isolation, and refusal when signature verification or JWKS retrieval fails.

These runs exercise existing behavior in the test environment. The browser recovery from an initial
Visa refusal remains pending independent review.

## Refresh after a Visa stop and notification dispatch

Access HEAD was `44aaa22a69c8a8ec3030cd90ef3367c7519d4380`. The development worktree had unrelated
edits.

`PARALLEL_WORKERS=1 bin/rails test test/controllers/visa/oauth_refresh_after_stop_test.rb test/jobs/op_outbox_dispatch_job_test.rb`
passed with 20 tests and 169 assertions. The token endpoint refuses refresh with `invalid_grant`
after the Visa root stops in both App and Org. The separate outbox tests exercise delivery state and
dispatch behavior with test doubles for external delivery.

## Sign-out and refresh concurrency follow-up

Both runs used their local test databases and worktrees with unrelated edits.

- Access `c5c3b976ae613f96469eafe10e49084d6e79fa32` passed six tests and 57 assertions
  in the sign-out and refresh race, OIDC logout rotation, and one-shot route suites.
- Governance `83971a8ee8f389f47f299f5783199b9dce614d27` passed 24 tests and 131 assertions
  for App and Org sign-out entry, the one-time notice store, and logout token verification.

```sh
# Access
direnv exec . bin/rails test test/operations/sign_out_refresh_race_test.rb \
  test/concurrency/oidc_logout_rotation_acceptance_test.rb \
  test/integration/routes/sign_out_oneshot_contract_test.rb
# Governance
direnv exec . bin/rails test test/controllers/base/{app,org}/sign_outs_controller_test.rb \
  test/adapters/{sign_out_notice_store_adapter,oidc_op_logout_token_verifier}_test.rb
```

Neither run produced failures, errors or skips. Live Org browser acceptance and
recovery after a Visa refusal remain open.
