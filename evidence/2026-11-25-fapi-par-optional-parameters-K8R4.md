# FAPI 2.0 Optional PAR Parameters

Commit: `a78de49b62ce2327765fdacb59208c3efc4cbee7`.

The worktree already contained extensive staged, unstaged, and untracked changes. Verification ran
against that worktree state; unrelated changes were preserved.

## Result

- App and Org PAR accept omitted `dpop_jkt`, `state`, and `nonce`, persist empty sentinels in the
  existing NOT NULL columns, and enforce proof-key binding at code redemption.
- The App and Org migrations update the three requested check constraints per realm. Their
  rollback paths refuse while empty sentinels remain.
- Callback redirects omit blank `state`; ID Tokens omit blank `nonce`, and decoding accepts an
  absent nonce while validating a present one.
- The PAR nonce limit is 512 bytes, with 511/512/513-byte coverage.

## Verification

- `direnv exec . env PARALLEL_WORKERS=1 bin/rails test` with the eight targeted controller,
  resolver, model, service, and value test files: **141 runs, 1,803 assertions, 0 failures, 0
  errors, 0 skips**.
- `bin/rubocop` on the 26 in-scope Ruby files: **no offenses**.
- Temporary schema-only dumps from the migrated App and Org test databases match the six updated
  pushed-request and PAR-context constraints in the two structure files. `db:verify_no_schema_drift`
  still reports 15 structure paths; unrelated schema dumps were not rewritten.
- `git diff --check` reports a pre-existing extra blank line at EOF in
  `adr/cosmos-identity-without-inertia.md:137`. Scoped tracked FAPI paths have no whitespace
  findings.

The official conformance suite remains unrun. Non-step-up `claims` handling remains outside this
slice.
