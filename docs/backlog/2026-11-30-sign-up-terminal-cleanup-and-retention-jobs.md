# Sign-up terminal cleanup and retention job improvements

Status: Items 1–2 implemented and database-verified on 2026-12-01. Item 3's `RetentionPurgeJob`
attribution is corrected: the job has no Chronicle policy lookup, and the available Chronicle
failure stack traces point to `StepUpAuditDeliveryJob#persist_chronicle!`. The required Step-Up
policy codes (`security` and `compliance`) are migration-owned and seed-replayed. The normal
retention purge path passed its regression test. Related:
[`plans/backlog/sign-up-physical-purge-worker.md`](../../plans/backlog/sign-up-physical-purge-worker.md),
[`plans/backlog/2026-11-03-chronicle-retention-policy-reference-rows.md`](../../plans/backlog/2026-11-03-chronicle-retention-policy-reference-rows.md),
[`adr/sign-up-cycle-cancellation-retention.md`](../../adr/sign-up-cycle-cancellation-retention.md),
[`docs/mermaid/idp-state-machine-transition-inventory.md`](../mermaid/idp-state-machine-transition-inventory.md#idp-client-sign-up-cleanup).

## Background

On 2026-11-30 `SignUpExpiryJob` stopped raising `GovernanceLookupUnavailableError` after each
expiry. The APP `EXPIRED` transition now writes cleanup `COMPLETED` and `cleanup_completed_at` in
the same transaction (inventory `idp-client-sign-up-cleanup:T009`), because Governance expires its
own unacknowledged registration claims (`ClientRegistrationExpiryJob` in Cockpit).

## Open items

### 1. CANCELLED and HALTED flows keep cleanup IDLE — implemented

The APP terminal transition now invalidates local email/telephone OTPs and social candidates, then
writes cleanup `COMPLETED` and `cleanup_completed_at` in the same owning-database transaction.
Governance continues to expire its own unacknowledged registration claims.

Cleanup completion proves local Auth artifacts were invalidated; it does not claim that a
Governance-owned cancellation committed.

### 2. Terminal sign-up flows are never purgeable — implemented

Every APP terminal sign-up transition now writes `discard_at` and `purge_eligible_at` in the same
transaction as the lifecycle edge. `ClientSignUpFlow::TERMINAL_RETENTION_PERIOD` owns the existing
30-minute physical-purge delay. The admission-binding / authorization-transaction purger chain
continues to perform child-before-parent deletion after its existing retention checks pass.

### 3. Missing Chronicle reference row reported as a `RetentionPurgeJob` failure — attribution corrected

The incident report supplied for 2026-11-30 states 549 `ActiveRecord::RecordNotFound` errors for
`ChronicleRetentionPolicy` with a `code` lookup. Inspection found no Chronicle policy lookup in
`RetentionPurgeJob`; its purge path selects the explicit retained-model allowlist. The available
Chronicle exception stack traces include `ChronicleRecordPolicy.retention_policy_for` from
`StepUpAuditDeliveryJob#persist_chronicle!`, which is the direct Step-Up policy lookup. The local
log timestamps are UTC, so matching entries dated 2026-11-29 UTC fall on 2026-11-30 in JST.

Step-Up event mappings select only `security` or `compliance`. Both required rows are migration-owned;
`security` has the owner-approved 365-day retention, and `db/seeds/chronicle_retention_policies.rb`
replays both rows idempotently after schema-only loads. Thus the supported remediation is to apply
the Chronicle migrations or replay seeds on a database whose fixed reference catalog is missing;
the code does not assign the 549 failures to `RetentionPurgeJob`. The retained logs do not expose
the event type for each failure, so the exact distribution and the reported count are not
independently reproduced.

The current code still maps successful sign-in / sign-out events to `ephemeral` and irreversible
audit events to `permanent`. Their retention meanings were explicitly left undecided in the linked
Chronicle reference-row backlog. No rows were added for those unrelated codes without an approved
duration. Existing `RetentionPurgeJob` normal-execution tests pass and cover its purge path
independently of Chronicle policy selection.

## Proposed job queue improvements

- **One owner per retention boundary.** `SignUpExpiryJob` only applies the lifecycle edge. Physical
  deletion belongs to the existing purger chain through `purge_for_parent!`. Do not restore
  `SignUpArtifactCleanup` as a separate worker unless Governance-owned artifacts return to Access.
- **Batching with SKIP LOCKED.** `SignUpExpiryJob` iterates with `in_batches` and locks each row
  through the transition. Select candidate ids with `FOR UPDATE SKIP LOCKED` so overlapping runs do
  not wait on rows held by a request.
- **Failure accounting instead of one raised exception.** The job currently records the first
  per-row failure and raises it after the sweep, which marks the whole Solid Queue execution failed.
  Emit a summary event (scanned, expired, skipped, failed) and raise only for deadlocks and
  infrastructure errors. Persistently failing rows need a visible signal that does not depend on
  reading `solid_queue_failed_executions`.
- **Failed execution monitoring.** `solid_queue_failed_executions` is not watched. Add a check that
  reports failed retention jobs by class and age, so repeated failures such as item 3 are visible
  without reading development logs.
- **Queue consistency.** `email_ceremony_transaction_purge` in `config/recurring.yml` has no
  `queue`, so it runs on `default` while the other purge jobs use `retention`. Align it or document
  why it differs.
- **Schedule review.** Ten ceremony purge jobs run every 15 minutes on separate entries. Consider
  one retention dispatcher that runs each purger with a bounded batch budget, to reduce scheduler
  noise and make ordering explicit (lifecycle expiry before physical purge).

## Verification when selected

- Model tests for terminal edges: cleanup status, `cleanup_completed_at`, `discard_at` and
  `purge_eligible_at` are written in the lifecycle transaction.
- Purger tests: a terminal flow becomes purgeable after the retention boundary and its parent
  transaction is deleted; an in-progress or cleanup-incomplete flow still blocks it.
- Job tests for the summary event and for deadlock retry.
