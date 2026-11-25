# Monolith Remnants and Revocation Cleanup Evidence

Date: 2026-11-23
HEAD: `6cf35a3b94c8090c8e4fe6d7996fdff609109315`
Worktree: Initially clean; this task's uncommitted changes affected the checks below. No commit was
created.

## Changes

- Removed the 17 verified dead controller concerns, their dead-only services/codec/errors, the unused
  telephone controller, session committer, local back-channel adapter, and two unused layout
  partials. Removed only tests and invariant references for those deleted paths; retained active
  social callback state, Turnstile verification, Sign-in, Org binding and other live paths.
- Removed Auth and Visa `.com` host references from implementation/configuration and added regression
  coverage for routing, Host Authorization, the FQDN registry, redirect targets, OIDC resource types
  and Jump issuer namespaces. Existing non-auth `.com` product hosts and the hash-pinned historical
  Jump graph fixture remain.
- Removed the Governance push routes, controllers, verifier, coordinator, command operation/value,
  acknowledgement codec, route ownership entry, push-only tests and OpenAPI path. Regenerated the
  bundled OpenAPI documents.
- Retained `OpAppGovernanceRevocationReceipt` and `OpOrgGovernanceRevocationReceipt` models and
  tables. The APP authorization-result finalizer still reads APP receipts. No migrations, structure
  files, receipt data or `rp_*` databases were changed. No database drops, credential edits or gem
  changes were made.
- Removed push-only environment settings (names only):
  `GOVERNANCE_APP_REVOCATION_ISSUER`, `GOVERNANCE_APP_REVOCATION_JWKS_URL`,
  `GOVERNANCE_ORG_REVOCATION_ISSUER`, `GOVERNANCE_ORG_REVOCATION_JWKS_URL`.
- Updated current README, ADR, handoff, API standard exception, work orders and affected backlog/
  state-inventory notes. The older audit entries are labeled as historical where their removed code
  is still discussed.

## Verification

- `direnv exec . bin/rails zeitwerk:check`: passed; application eager load reported “All is good!”
  with a MessagePack load-order warning.
- `direnv exec . bin/rails routes` with a no-match check for `revocation_command`: passed; no route
  remains.
- Read-only Rails runner checks for retired-host route refusal, current/retired FQDN registry slots,
  old-origin redirect denial and unsupported `corporate` OIDC type: passed.
- Read-only Rails runner check using the real `ActionDispatch::HostAuthorization`: current Auth/Visa
  hosts were accepted and retired `.com` hosts were refused.
- Targeted RuboCop on all changed, non-deleted Ruby files: passed, 23 files and no offenses.
- Full `bin/rubocop`: not clean; 170 offenses remain in the repository-wide scan. All 23 changed
  Ruby files passed the targeted scan; the reported full-scan offenses are outside that set.
- `bundle exec erb_lint --lint-all`: passed, 1004 files and no errors.
- `bin/brakeman` wrapper: its latest-version lookup crashed because it received no release record.
  `bundle exec brakeman --quiet --no-pager --exit-on-warn --exit-on-error` bypassed that lookup and
  passed with zero warnings.
- Bun format, lint, typecheck verification, typecheck, dead-code and OpenAPI lint steps passed.
  `bun run check` stopped at `openapi:verify` because the tracked bundles now differ from HEAD by
  the intended endpoint removal. Rebundling succeeded and a second bundle produced identical
  checksums.
- Targeted `bin/rails test` could not reach assertions: Rails' test-schema check could not connect
  through the configured worktree PostgreSQL socket (`tmp/sock/pg`). The socket returned no response;
  the existing PostgreSQL container itself reported healthy. `database_consistency` was stopped
  after the same connection failure. No migration or database mutation was run.
- `git diff --check`: passed. No changes were made under `config/credentials/`, `Gemfile*`, or `db/`.

No receipt row counts were taken because no receipt table or data removal was attempted.
