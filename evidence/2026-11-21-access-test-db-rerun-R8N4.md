# Access test database rebuild and sign-flow rerun

Tested Access revision `b79ba61a4324e35e11b14c9111a99823cc22cd63`. The worktree
contained unrelated edits. The follow-up scoped run also included the two
explicit fixture-list corrections in the commit containing this record.

## Database preparation

`direnv exec . env RAILS_ENV=test bin/rails runner` verified the PostgreSQL
catalog via `Umaxica::TestEnvironment::DatabaseSafety.verify_catalog!`. The
verified write targets were 15 test databases on Access's fixed local Unix
socket. Under `flock -n tmp/parallel-test-databases.lock`, this command
dropped and recreated those 15 databases and completed 742 source migrations:

```sh
direnv exec . env RAILS_ENV=test bin/rails db:drop db:create db:test:prepare
```

The preparation task used `migrate(skip_initialize: true)`. Development,
production and Governance databases were outside the operation.

## Sign-flow tests

```sh
direnv exec . env RAILS_ENV=test bin/rails test \
  test/controllers/auth/app/base_app_{email,apple,google,telephone}_registration*_test.rb \
  test/controllers/auth/app/{app_sign_in_history,base_app_email_sign_ins_controller,passkey_challenge_availability}_test.rb \
  test/controllers/auth/app/sign/in/secrets_controller_test.rb \
  test/controllers/visa/{oauth_pushed_authorization_requests_controller,oauth_refresh_after_stop,op_dependent_endpoints_unavailable}_test.rb \
  test/controllers/visa/app/sign/in/resolutions_controller_test.rb \
  test/services/visa/app/oidc_authorization_result_finalizer_test.rb \
  test/integration/{oidc_logout_realm_acceptance,oidc_current_device_logout,oidc_logout_enqueue_failure}_test.rb \
  test/jobs/op_outbox_dispatch_job_test.rb
```

The first run completed 191 tests and 2,550 assertions with four fixture
foreign-key errors and zero assertion failures. The two affected suites load
Org tokens and now explicitly load the referenced binding-method and DBSC
status fixtures. The same scope passed with 191 tests, 2,626 assertions,
zero failures, errors or skips. Scoped RuboCop passed on both changed suites.

## Full local CI

`direnv exec . env RAILS_ENV=test bin/ci` exited 1. The fixture correction
was made while CI was running, before the Rails step. Neither affected suite
appeared among the Rails failures. Database setup, Rails boot and the
authentication invariant gate passed. The invariant gate ran 21 tests and
90 assertions with zero failures or errors.

The full Rails suite ran 5,970 tests and 40,789 assertions with 58 failures,
six errors and zero skips. Repository knowledge, JavaScript style and tests,
Ruby style (174 offenses), and Brakeman also failed. Compared with the earlier
working-tree run at `32d18930d37453f9e668a52b93fe9f809846f583`, 63 failing test
names recurred, six cleared, and one appeared only in this full run.
The newly observed email fingerprint realm-separation failure did not recur
under `bin/rails test test/lib/identifier_history_fingerprint_verifier_test.rb:171`
(two tests and eight assertions passed). Its full-suite cause remains open.
A clean-branch baseline and browser acceptance were outside this run.
