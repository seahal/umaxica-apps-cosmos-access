# PostgreSQL Read-Replica Removal

Date: 2026-11-23
Repository: `umaxica-apps-cosmos-access`
`git rev-parse HEAD`: `72009faeee9c67eb0c73d704cbfe77223377d6f9`

## Worktree and Scope

The shared worktree already contained extensive staged, unstaged, and untracked changes before this
task. Verification below ran against that dirty worktree. Task edits were limited to the paths listed
below; unrelated hunks in overlapping files were preserved. No commit, reset, checkout, push,
credential-file edit, primary database deletion, or other-repository change was made.

## Changes

- Removed the 13 replica configurations from development and test. Direct Rails configuration
  inspection reports 15 database entries in each environment and no replica entries. All 13
  abstract records now map `reading` to their primary, and signed session-reference lookup uses
  `writing` explicitly.
- Removed the Compose replica service and volume declaration, replication provisioning and settings,
  replica pgAdmin records, and `podman/psql-sub/`. Kept the primary service, its `pg_cron` setup, and
  the primary health checks.
- Simplified test preparation, schema drift inspection, database safety validation, and parallel
  cloning for primary test databases. Added a synthetic-config safety check and an integration
  regression test that proves an active session can issue a code, revokes that session outside the
  browser, then immediately requests `/oauth/authorize` from the same browser and asserts no new
  code.
- Updated current database and port documentation, amended the connection-naming, TLS, and staging
  topology ADRs, and marked the related test-clone proposal's replica portion superseded.
- Reworded stale application comments that described read-replica lag. No application or library
  code explicitly calls `connected_to(role: :reading)`; the only remaining replica check in
  `app/`/`lib/` is the test-database safety guard that rejects a synthetic replica configuration.

### Task-scoped changed paths

Some paths below already contained unrelated dirty work before this task.

- Configuration and application: `.envrc`, `README.md`, `compose.yaml`, `config/database.yml`,
  `config/environments/development.rb`, `config/initializers/flipper.rb`,
  `config/initializers/pghero.rb`; `app/controllers/concerns/authentication_current_resource_resolver.rb`,
  `app/jobs/dpop_proof_state_purge_job.rb`, `app/jobs/security_consumed_jti_purge_job.rb`,
  `app/jobs/security_one_time_reveal_purge_job.rb`, `app/services/base_auth_admission_coordinator.rb`,
  `app/models/concerns/signed_session_reference.rb`, `app/models/client_chronicle.rb`,
  `app/models/operator_chronicle.rb`, `app/models/chronicle_record.rb`,
  `app/models/occurrence_record.rb`, `app/models/op_base_app_record.rb`,
  `app/models/op_base_org_record.rb`, `app/models/rp_base_app_record.rb`,
  `app/models/rp_base_org_record.rb`, `app/models/rp_core_app_record.rb`,
  `app/models/rp_core_org_record.rb`, `app/models/rp_edit_org_record.rb`,
  `app/models/rp_palm_app_record.rb`, `app/models/rp_tech_org_record.rb`,
  `app/models/rp_warp_app_record.rb`, `app/models/rp_warp_org_record.rb`.
- Podman and pgAdmin: `podman/pgadmin/pgpass`, `podman/pgadmin/servers.json`,
  `podman/psql-pub/entrypoint.sh`, `podman/psql-pub/pg_hba.conf`,
  `podman/psql-pub/postgresql.conf`; deleted `podman/psql-sub/Containerfile`,
  `podman/psql-sub/entrypoint.sh`, `podman/psql-sub/pg_hba.conf`, and
  `podman/psql-sub/postgresql.conf`.
- Test infrastructure: `lib/tasks/db_verify_no_schema_drift.rake`,
  `lib/tasks/test_db_prepare.rake`, `lib/umaxica/test_environment/database_safety.rb`,
  `test/config/test_environment_edge_contract_test.rb`,
  `test/integration/health_endpoints_test.rb`,
  `test/integration/out_of_band_op_session_revocation_authorize_test.rb`,
  `test/models/client_token_test.rb`, `test/support/parallel_test_database_cloner.rb`,
  `test/support/parallel_test_database_cloner_test.rb`,
  `test/tooling/compose_host_port_exposure_test.rb`, and
  `test/unit/database_password_config_test.rb`.
- Current docs and decisions: `adr/README.md`, `adr/backend-transport-tls-enforcement.md`,
  `adr/staging-aurora-postgresql-topology.md`, `adr/surface-database-connection-naming.md`,
  `docs/architecture/database-boundaries.md`, `docs/architecture/dds.md`,
  `docs/architecture/hld.md`, `docs/backlog/2026-11-09-test-database-clone-strategy-proposal.md`,
  `docs/backlog/2026-11-11-no-automatic-replica-reads.md`,
  `docs/operations/aws-production-service-inventory.md`,
  `docs/operations/backend-transport-security.md`,
  `docs/operations/container-engine-podman-notes.md`, `docs/operations/db-workflow.md`,
  `docs/operations/devcontainer-cli-podman-startup.md`,
  `docs/operations/development-credential-provisioning.md`,
  `docs/operations/development-host-port-exposure.md`,
  `docs/operations/fakecloud-migration-verification.md`,
  `docs/operations/global-portability.md`, `docs/operations/local-aws-fakecloud.md`, and
  `docs/operations/postgresql-version-tracking.md`.

## Verification

| Command | Result |
| --- | --- |
| `bin/rails zeitwerk:check` | Passed; ended with “All is good!”. Rails emitted a MessagePack load-order warning during boot. |
| Development Rails runner inspecting both `development` and `test` database configurations | Passed: 15 configured databases in each environment; zero names ending `_replica`, zero `replica: true`, and zero replica database names. |
| `ruby test/tooling/compose_host_port_exposure_test.rb` | Passed: 4 runs, 7 assertions, 0 failures/errors/skips. |
| `docker compose -f compose.yaml config --services` | Passed; services are `primary`, `valkey`, `valkey-cache`, `valkey-kvs`, `cloudflare-tunnel`, and `fakecloud`. |
| `grep -rn "_replica\|replica: true\|5433\|replication_slot" config/ app/ compose.yaml podman/` | Passed: zero matches. |
| Explicit search for `connected_to(role: :reading)` under `app/` and `lib/` | Passed: no calls found. |
| `bash -n podman/psql-pub/entrypoint.sh`; `ruby -c test/integration/out_of_band_op_session_revocation_authorize_test.rb`; `git diff --check` on task paths | Passed. |
| Scoped `bin/rubocop` on 35 task-changed Ruby files | 35 inspected; 13 offenses, all present at `HEAD`: 12 line-length offenses in `test/models/client_token_test.rb` and one duplicate-branch offense in `app/controllers/concerns/authentication_current_resource_resolver.rb`. Separate `git show HEAD:<path> | bin/rubocop --stdin ...` checks confirmed the baseline offenses. The new integration test has no offenses. |
| Requested Rails test list and the new integration test | Blocked before test bodies by `db:test:prepare`; see the database finding below. |

A later broad `git diff --check` over whole directories also reported trailing whitespace in
`test/services/client_auth_passkey_authenticator_test.rb` and a blank line at EOF in
`adr/cosmos-identity-without-inertia.md`. Both files contain unrelated worktree changes outside this
task scope; they were left untouched. The task-scoped diff check passed.

The repository rule `project/no-environment-tests.mdc` prohibits Minitest checks that construct or
inspect development/test environment configuration. Therefore no static test that reads the actual
`development` and `test` configurations was added. A normal development Rails runner inspected both
loaded configuration sections directly, and the test-database safety unit test uses a synthetic
replica config to exercise its fail-fast guard.

## Local Database and Container Findings

The specified test suite and the new integration test both stopped during test database preparation
at migration `20260501000000 LoadInitialOrgTicketSchema` with
`PG::DuplicateTable: relation "organization_invitations" already exists`. A read-only query of
`test_op_base_org_db` confirmed that the table exists while migration version `20260501000000` is
absent. No database was dropped or reset, and no `rp_*` primary database was deleted. The Rails test
bodies, including the new regression test, remain unverified until this database state is repaired
under an approved recovery plan.

A read-only catalog query found these 13 stale test replica databases:

```text
test_chronicle_replica_db
test_occurrence_replica_db
test_op_base_app_replica_db
test_op_base_org_replica_db
test_rp_base_app_replica_db
test_rp_base_org_replica_db
test_rp_core_app_replica_db
test_rp_core_org_replica_db
test_rp_edit_org_replica_db
test_rp_palm_app_replica_db
test_rp_tech_org_replica_db
test_rp_warp_app_replica_db
test_rp_warp_org_replica_db
```

`podman ps -a` showed `cosmos-access-devcontainer-replica` exited. A read-only volume listing found
both `cosmos-access_primary-data` and the orphaned `cosmos-access_replica-data`. No container or
volume cleanup was run. Owner cleanup commands, if approved:

```sh
podman rm cosmos-access-devcontainer-replica
podman compose --project-name cosmos-access -f compose.yaml up -d --force-recreate primary
podman volume rm cosmos-access_replica-data

for database in \
  test_chronicle_replica_db \
  test_occurrence_replica_db \
  test_op_base_app_replica_db \
  test_op_base_org_replica_db \
  test_rp_base_app_replica_db \
  test_rp_base_org_replica_db \
  test_rp_core_app_replica_db \
  test_rp_core_org_replica_db \
  test_rp_edit_org_replica_db \
  test_rp_palm_app_replica_db \
  test_rp_tech_org_replica_db \
  test_rp_warp_app_replica_db \
  test_rp_warp_org_replica_db
do
  podman exec cosmos-access-devcontainer-primary \
    psql -X -h localhost -U root -d db -v ON_ERROR_STOP=1 \
    -c "DROP DATABASE IF EXISTS \"$database\" WITH (FORCE)"
done
```

The database loop contains only the 13 replica database names; it does not name any primary test
database. Do not execute the test database cleanup until the owner approves the specific recovery
plan. The replica volume name was confirmed by the local volume listing; the owner should still
verify it is unused before removal.
