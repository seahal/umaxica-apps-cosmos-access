# Auth App admission lock split

HEAD: `74fb23889174d30fb4ee2c61249a5975f142b777`.

Verified an uncommitted worktree snapshot with the Auth App three-layer ceremony changes,
the five Governance HTTP lock splits, the updated Passkey and Secret controller tests, and
other existing worktree edits. The touched Ruby files matched the tested snapshot when
compared after the suite. Existing Mermaid diagram deletions and moves were left untouched.

The configured development PostgreSQL failed startup after an invalid checkpoint. The
Rails verification used the repository's direnv environment, a temporary source snapshot,
and network-disabled disposable PostgreSQL 18.7 on the snapshot's configured Unix
socket. The snapshot used `PARALLEL_WORKERS=1` and was prepared with
`RAILS_ENV=test bin/rails db:create db:test:prepare`. The existing database volume was
not changed.

- `direnv exec .` loaded the environment for this Rails command in the snapshot:

  ```sh
  bin/rails test test/controllers/auth/app/base_app_email_sign_ins_controller_test.rb \
    test/controllers/auth/app/sign/toggles_controller_test.rb \
    test/controllers/auth/app/sign/in/passkey/options_controller_test.rb \
    test/controllers/auth/app/sign/in/passkey/verifications_controller_test.rb \
    test/controllers/auth/app/base_app_email_registrations_controller_test.rb \
    test/controllers/auth/app/base_app_telephone_registrations_controller_test.rb
  ```

  Passed with 36 tests and 522 assertions. The Passkey cases cover a real admitted
  browser, matching locator and signed query binding, missing or invalid query binding,
  an owned signed wrong-phase POST that halts the Flow, and a successful response
  discarded after the Flow halts during verification.
- `bin/rails test test/controllers/auth/app/base_app_telephone_registration_birthdates_controller_test.rb test/controllers/auth/app/base_app_telephone_registration_passkeys_controller_test.rb test/controllers/auth/app/sign/in/secrets_controller_test.rb`
  passed with 8 tests and 74 assertions. Coverage includes cancellation during
  Telephone attestation verification, successful registration, and Secret refusal
  with a durable halted Flow and no authentication evidence.
- `bin/rubocop` passed for the 11 touched Ruby files. `bundle exec erb_lint --lint-all`
  passed for 1,028 files. `bun run test:unit` passed with 63 tests across 5 files.
  `git diff --check` passed.

The lock boundary was inspected at each dispatch and at each local finalization.
The controller regression simulates a competing Flow transition during authentication,
not independent-connection lock latency. These checks do not verify a live Governance
deployment or the full Rails suite.
