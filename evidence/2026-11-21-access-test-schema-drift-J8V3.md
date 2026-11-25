# Access test database schema drift

Access HEAD: `486f2a0d9fc0d0b965bdb9619a9bb6cbff939f27`. The worktree included
unrelated migration and structure changes.

After the full CI run, a scoped Rails invocation stopped during migration
`20260501000000` with `PG::DuplicateTable` for `organization_invitations`.
A read-only transaction on the configured `test_op_base_org_db` confirmed
that the table exists and the `schema_migrations` table has zero rows.
The initial migration creates the table. The database schema and its
migration history are out of sync.

The observation does not identify the process that changed the database,
or attribute the earlier full CI failures to this condition. No migration
versions were inserted and no tables were dropped. The failed tests need
a test database prepared with matching schema and migration history.

A follow-up read-only inventory found zero migration receipts in all 15 configured
writer test databases, including the App and Org Visa databases. The test preparation
guard requires all verified writer databases in its scope. An App-only preparation
would therefore bypass the repository's supported initialization contract and was not
attempted.
