# OP Chronicle audit writes fail on Governance public identifiers

Archive note: closed and archived on 2026-11-23 (implemented and verified in `evidence/2026-11-22-chronicle-identity-reference-7J4Q.md`; historical outbox replay remains tracked in `docs/backlog/2026-11-21-op-refresh-reuse-chronicle-identity.md`).

Status: Open; recorded at the owner's request on 2026-11-22. Direction decided (owner): store an
explicit external reference. Implementation is queued as a work order for an agent (below); schema
changes wait for owner approval of the phase 1 design.

Related: [`2026-11-21-op-refresh-reuse-chronicle-identity.md`](../../../docs/backlog/2026-11-21-op-refresh-reuse-chronicle-identity.md)
(the refresh reuse case of the same defect).

## Observation (2026-11-22, development)

- Visa sign-out confirmation (`Visa::{App,Org}::Oidc::Logouts::ConfirmationsController#create`)
  calls `AuthenticationLogoutable#record_logout_audit`, which calls
  `AuthenticationAuditWriter.write_reference` with `root.subject_public_id`, the Governance-owned
  alphanumeric public identifier, as both subject and actor.
- `client_chronicles` and `operator_chronicles` store `subject_id` and `actor_id` as `bigint NOT NULL`
  (`db/chronicle_structure.sql`). `ClientChronicle` declares `attribute :subject_id, :string`, but the
  column stays bigint.
- The INSERT fails with `ActiveRecord::StatementInvalid`: Rails casts `actor_id` to `0` and
  PostgreSQL refuses `subject_id`. The writer emits `authentication.audit.write_failed` and stores a
  `chronicle_outbox_entries` row; no Chronicle row is written.
- `log/development.log` and `log/development.log.0` contained 8 failures each on 2026-11-22, all from
  logout confirmation. Sign-out itself succeeded.

The same writer has three callers, and all pass public identifiers:

1. `app/controllers/concerns/authentication_logoutable.rb` (logout, App and Org)
2. `app/controllers/visa/{app,org}/authority_controller.rb`, `write_browser_refresh_audit`
3. `app/operations/refresh_token_reuse_activity_recorder.rb` (refresh token reuse)

## Impact

Authoritative audit events for sign-out, browser refresh and refresh token reuse never reach the
Chronicle tables. This breaks the `AGENTS.md` requirement to persist audit and security events as
records. The outbox keeps the references, but projection back into Chronicle is unverified.

## Decided direction (owner, 2026-11-22)

- Do not coerce public identifiers into numbers and do not reload Governance-owned actors.
- Store the identity as an explicit external reference; do not change the existing numeric columns
  to text.
- Keep existing numeric-reference rows unchanged in value and meaning.
- A failed audit write must not undo revocation or sign-out; keep the best-effort write with outbox
  recovery.

## Work order for an agent

Work in the current worktree. Preserve unrelated staged, unstaged and untracked changes; do not
stash. Do not commit. Read `AGENTS.md` and at least these rules first:
`generic/rails-change-discipline.mdc`, `generic/migrations.mdc`, `generic/data-shape-design.mdc`,
`project/identifiers.mdc`, `generic/fail-fast.mdc`, `generic/no-silent-fallback.mdc`,
`generic/no-compatibility-layer.mdc`, `generic/testing.mdc`, `generic/no-test-only-code.mdc`,
`project/static-invariant-guards.mdc`, `generic/repository-language.mdc`,
`adr/application-logging-boundary.md` and `docs/security/observability-boundary.md`.

### Phase 1: survey and design, then stop for owner approval

1. List every reader and writer of `subject_id` and `actor_id` on `client_chronicles` and
   `operator_chronicles`: model callbacks and validations, other writers such as
   `ChronicleCapturable`, outbox projection or recovery jobs, retention and purge, Blazer queries,
   tests and fixtures. Note any writer that still stores numeric references.
2. Establish whether anything projects `authentication.audit.write_failed` outbox entries back into
   Chronicle rows, and how.
3. Propose a design covering:
   - the external reference columns (name following existing conventions and `identifiers.mdc`),
     type, length bound, NOT NULL and indexes;
   - how numeric-reference rows and external-reference rows are distinguished without NULL
     (for example a reference kind as a reference table or enum) and how existing rows are filled;
   - the new `AuthenticationAuditWriter.write_reference!` signature, which must make numeric IDs and
     external references impossible to confuse, and the fate of `attribute :subject_id, :string`;
   - whether to re-project the outbox entries already stored in development;
   - reversibility, expected backfill size and the recovery procedure.
4. Report in the conversation and wait for owner approval. Do not run migrations or change the schema
   before approval.

### Phase 2: implementation after approval

- Chronicle migration under `db/chronicle_migrate/` and the updated `db/chronicle_structure.sql`.
- `ClientChronicle`, `OperatorChronicle`, `AuthenticationAuditWriter` and the three callers, for App
  and Org.
- Outbox recovery carries the external reference.
- Update this entry and the related refresh reuse entry, plus affected current docs and ADRs.

### Acceptance

- For App and Org, logout confirmation, browser refresh and refresh token reuse each write one
  Chronicle row with the Governance public identifier unchanged, and no
  `authentication.audit.write_failed` is emitted.
- Existing numeric-reference rows are unchanged.
- No new or existing column uses NULL to represent a state.
- With the audit database unavailable, revocation and sign-out still succeed and the outbox entry
  keeps the correct references.
- No new sensitive data (tokens, cookies) reaches logs or diagnostics.

### Tests

- Success for App and Org across the three callers.
- Failure: an audit write failure leaves the primary operation successful and enqueues the outbox
  entry.
- Boundaries and classes: empty and nil references are refused; a digits-only public identifier is
  stored as an external reference; if a length bound exists, test just below, at and just above it;
  a numeric path cannot accept an external reference silently.
- The existing failures in `test/operations/refresh_token_reuse_activity_recorder_test.rb` pass.
- No test-only branches in production code and no `send` to private methods.

### Verification

```bash
bin/rails test test/operations/refresh_token_reuse_activity_recorder_test.rb
bin/rails test <added or changed test files>
bin/rubocop <changed Ruby files>
```

Run the migration up and down on the development and test databases. If possible, sign out once in
development and confirm a Chronicle row is written and `log/development.log` shows no
`authentication.audit.write_failed`; ask the owner when a browser step is needed. Record results in
`evidence/` with the full `git rev-parse HEAD` and whether uncommitted changes affected them.
