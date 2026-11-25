# Access: No Automatic Replica Reads (2026-11-11)

Owner: Access. Status: implementation complete 2026-11-23; Rails test verification blocked by an
existing database migration conflict.

## Problem (observed 2026-11-11)

`config/initializers/multi_db.rb` enables Rails automatic role switching:

```ruby
config.active_record.database_selector = { delay: 10.seconds }
config.active_record.database_resolver = ActiveRecord::Middleware::DatabaseSelector::Resolver
config.active_record.database_resolver_context = ActiveRecord::Middleware::DatabaseSelector::Resolver::Session
```

GET and HEAD requests read from a replica unless the same browser session wrote within the delay.
The delay protects only against a browser not seeing its own writes. A revocation written by someone
else (an operator's force sign-out, a disabled account, a revoked passkey) is not covered: the
affected person's browser has not written recently, so a following `GET /oauth/authorize` can read a
lagging replica, see the revoked OP session as valid and issue a code silently. Increasing `delay`
does not help, and replica lag can exceed any delay during incidents.

## Decision (owner, 2026-11-11)

Access reads everything from the primary. Remove the three automatic-switching settings. Access is
an OpenID Provider only and nearly all its reads are authentication or authorization decisions;
there is little to offload. Performance is measured first if it becomes a concern
(`docs/backlog/2026-11-10-access-postgres-first-state-storage.md`).

## Work order (Codex)

```
Remove database_selector, database_resolver and database_resolver_context from
config/initializers/multi_db.rb so every read uses the primary. Check that no code relies on
connected_to(role: :reading) for authentication, authorization, OP session, token, credential or
account-state reads; report any other reading-role use. Add a request test: after an OP session is
revoked by a server-side write outside the browser's session, an immediate GET /oauth/authorize from
that browser does not issue a code. Run the affected tests and bin/rubocop. No commit.
```

## Completion (2026-11-23)

Access now has no separate PostgreSQL read-replica configuration or local replication service.
Development and test define only the 15 primary databases; all abstract records map both Rails roles
to their primary, while signed session-reference lookups use the writing role explicitly. The
Compose replica service, replica volume declaration, replica-only Podman configuration, replication
role and slot provisioning, and pgAdmin replica entry were removed. Test database preparation,
parallel cloning, schema drift checks, and safety validation now operate on primary test databases
only.

A request/integration regression test first confirms that a valid OP browser session can issue a
code, then revokes that session directly on the server and immediately makes a second
`GET /oauth/authorize` from the same browser. It asserts `login_required` and no new authorization
code. The test body could not run because test database preparation encounters an existing
`organization_invitations` table while applying `LoadInitialOrgTicketSchema` in
`test_op_base_org_db`. No database was dropped or reset. Local container and orphan-volume cleanup
remains an owner operation; see the task evidence record for exact names and commands.
