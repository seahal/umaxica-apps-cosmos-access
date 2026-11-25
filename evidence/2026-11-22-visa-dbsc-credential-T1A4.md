# Visa DBSC bound-cookie credential verification

The worktree was based on `fc9edf6d4b7fd577668e3886ed25b2985f93db9c`. Verification included
uncommitted T-1 changes and the concurrent worktree changes present in the verification copy.

- On an isolated network-disabled PostgreSQL 18.7 container, ran both credential migrations
  up/down/up in disposable App and Org development- and test-named databases. The parent tables
  used the production primary-key type. Confirmed table presence after each step, token primary key,
  NOT NULL columns, and the foreign key. Also loaded the complete App and Org test structures and
  compared the new table definitions, constraints and migration versions with actual schema dumps.
- `bin/rails test test/controllers/op_browser_session_request_test.rb test/controllers/dbsc_controller_test.rb
  test/controllers/dbsc_header_boundary_test.rb test/controllers/concerns/dbsc_registration_endpoint_wiring_test.rb
  test/services/dbsc` passed with 84 runs, 520 assertions, zero failures, errors or skips. The disposable
  databases needed five existing migrations after the structure load, reference seeds and local replica copies.
- Scoped RuboCop and `git diff --check` passed. The full `db:verify_no_schema_drift` task reported drift
  across all 15 schema dumps in the isolated copy. The T-1 definitions matched apart from generated
  `pg_attver` column metadata, which also differed across existing tables. The full drift gate remains open.
- No shared database was used.
