# Preserve identity references in Visa refresh reuse audits

Status: Implemented for new audit rows. Historical outbox recovery remains open.
to its schema or historical records. 2026-11-22: logout and browser refresh
audits fail the same way; the decided direction and work order are in
[`2026-11-22-op-chronicle-external-identity-reference.md`](../../plans/archive/0004-closed-backlog-2026-11/2026-11-22-op-chronicle-external-identity-reference.md) (archived; implemented for new audit rows).

Visa's browser cookie refresh still rotates credentials. On reuse, the issuer
revokes the token family and calls `RefreshTokenReuseActivityRecorder`. The
recorder passes the Governance-owned public identifier as the subject and actor
reference. `AuthenticationAuditWriter.write_reference!` writes those references
into Chronicle columns whose current type is bigint. The expected audit row
cannot represent an alphanumeric identifier. The best-effort path attempts to
enqueue recovery. Successful recovery for these records has yet to be verified.

On Access revision `4664c937fd61c16c026aa11f69d3077ea477f689` with unrelated
worktree changes, the recorder and actor reference suites ran six tests and 41
assertions with three failures. They include missing direct audit records for
both realms. This item concerns the rotating browser credential, not the
confidential OAuth refresh grant.

Choose how Chronicle will store the external identity reference while
preserving existing numeric references and historical records. Prefer an
explicit external reference representation over coercing public identifiers
into numbers or reloading Governance-owned actors. Verify App and Org audit
writes and recovery, including token family data filtering, while preserving
revocation if the audit sink is unavailable.

A focused regression on the local Access test databases confirmed that when
the direct App audit write fails on an alphanumeric identifier, the pending
outbox entry retains the exact subject and actor references and the revocation
result. Both outbox tests passed with 18 assertions. This confirms enqueue
behavior. Projection into the Chronicle table still needs a storage decision.

## Approved storage and recovery

The same bigint mismatch affected App and Org logout confirmations and browser
refresh audits. All three browser paths now copy the Governance subject and
actor public IDs verbatim into dedicated Chronicle columns. Each reference has
an explicit numeric or Governance public-ID kind. Numeric history keeps its
original values, and the migration requires no row backfill. The new columns
are non-null and database checks enforce the representation for each kind.

If an audit insert fails, the writer attempts to save the unchanged recovery
payload with sanitized context. Both writes use the Chronicle database. A full
database outage therefore requires manual recovery, while logout or revocation
can still complete. Existing pending entries were left in place. This change
does not perform replay. A data-preserving deployment rollback keeps the new
columns after Governance references have been recorded.
