# Governance Push Revocation Removal Evidence

Date: 2026-11-23
HEAD: `6cf35a3b94c8090c8e4fe6d7996fdff609109315`
Worktree: Initially clean; uncommitted changes from this task affected verification. No commit was
created.

The Visa App and Org push routes, controllers, verifier, coordinator, command writer/value,
acknowledgement codec, route-owner entry, push-only tests and OpenAPI path were removed. The four
removed push-only environment setting names are `GOVERNANCE_APP_REVOCATION_ISSUER`,
`GOVERNANCE_APP_REVOCATION_JWKS_URL`, `GOVERNANCE_ORG_REVOCATION_ISSUER`, and
`GOVERNANCE_ORG_REVOCATION_JWKS_URL`. No values were read out or recorded.

The APP authorization-result finalizer still reads `OpAppGovernanceRevocationReceipt`. Both APP
and Org receipt models and tables remain, including existing records. No migrations, structure-file
changes, drops or row-count queries were performed. No pull replacement is implemented. The owner
work order and ADR now record this status.

Verification: the route inventory contains no revocation-command route; `zeitwerk:check` passed;
targeted RuboCop, ERB lint and direct Brakeman scanning passed. Minitest and database consistency
could not reach the test database because the configured worktree PostgreSQL socket did not respond.
The full results and remaining check limitations are recorded in
[`monolith-remnants-cleanup-A8Q2`](2026-11-23-monolith-remnants-cleanup-A8Q2.md).
