# Visa App and Org DBSC foreign key migrations

- Access input HEAD: `fc9edf6d4b7fd577668e3886ed25b2985f93db9c`.
- Governance input HEAD: `ee7adee90d120666a83dc8d20065fa5b27773aa0`.
- Both development servers and the Rails tests used their current worktrees, including concurrent
  uncommitted changes. The DBSC migrations and this record are the scope of this change.

Rails had refused Visa requests while the DBSC migrations were pending. The previous test migration
attempt stopped on the Org credential table's validated foreign key. The App and Org credential and
challenge create migrations now add their foreign keys with `validate: false`. Each realm has a
subsequent migration that validates both constraints. Schema dumps generated into temporary files
confirmed all four foreign keys were validated and retained `ON DELETE CASCADE`.

## Verification

- `direnv exec . bin/rails db:migrate:op_base_app db:migrate:op_base_org` exited successfully. The
  corresponding `db:migrate:status` tasks listed all three DBSC migrations as applied in each
  development database.
- `bin/rubocop` scoped to the six migrations inspected 6 files with no offenses.
- `bin/rails test` for the DBSC controller, record adapter, registration and verification services,
  Org pushed authorization navigation, and App session resolution passed with 56 runs, 263
  assertions, and no failures, errors or skips.
- Adding the Visa PAR controller suite gave 92 runs, 871 assertions and 2 failures. A separate run
  reproduced both failures. The replayed-assertion and DPoP thumbprint cases each saw 2 pushed
  requests where they expected 1. The PAR suite has other uncommitted changes. The cause and
  baseline of these failures were not established in this run.
- `RAILS_ENV=test bin/rails db:verify_no_schema_drift` failed across 15 schema dumps, including both
  OP dumps. Repository dump files contain concurrent changes and were left out of the commit.

## Development Chromium

Each realm used a separate browser context and a dedicated development account with a virtual
WebAuthn authenticator. Both started at the Base sign-in entry and passed through Visa and Auth.

| Realm | Auth passkey options | Auth verification | Visa result | Base callback | Base dashboard                  |
| ----- | -------------------- | ----------------- | ----------- | ------------- | ------------------------------- |
| App   | 200                  | 303               | 303         | 303           | 200, including a direct revisit |
| Org   | 200                  | 303               | 303         | 303           | 200, including a direct revisit |
