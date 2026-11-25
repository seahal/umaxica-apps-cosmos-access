# Access Inertia, React, and Vite removal

Date: 2026-11-23

Repository HEAD: `72009faeee9c67eb0c73d704cbfe77223377d6f9`.
The working tree contained extensive staged, unstaged, and untracked changes before this task.
Verification ran against that dirty tree; unrelated changes were preserved.

## Delivered

- Removed the Rails Inertia concerns, Visa Inertia layouts, Inertia initializer, session history
  flag plumbing, test helper, and Vite initializer/configuration/command.
- Removed the Vite production asset stage and manifest copy. The Containerfile's prior production
  builder compiled Bootsnap only.
- Removed the `inertia_rails` and `vite_rails` gems and direct Inertia, React, React Aria,
  Tailwind, Vite, Vitest, and React test dependencies. Regenerated `Gemfile.lock` and `bun.lock`.
- Deleted the tracked `src/` and `gait/` trees and React/Vite fixture tests while retaining Rails
  Playwright coverage.
- Kept the Turbo history protections on Visa layouts and opted logout/session-resolution forms out
  of Turbo submissions. Added static rejection patterns for future Inertia/Vite runtime wiring.
- Updated current developer, test, design, checklist, ADR, and backlog descriptions.

## Verification

| Command or observation | Result |
| --- | --- |
| Runtime Inertia scan of `app/`, `config/`, `lib/`, and `test/` | Only the static prohibition guard contains Inertia patterns. |
| Vite scan of `app/`, `config/`, `lib/`, `Procfile.dev`, and `Containerfile` | No Vite integration remains; generic invite wording was excluded. |
| `bundle install` | Passed; lockfile no longer resolves the Inertia Rails or Vite Rails gems. |
| `BUN_INSTALL=/tmp/bun-install bun install --ignore-scripts` | Passed and refreshed `bun.lock`. |
| `direnv exec . bin/rails zeitwerk:check` | Passed: Zeitwerk reported the application is good. |
| Focused RuboCop for the 17 affected Ruby files | Passed with no offenses. |
| `bundle exec erb_lint --lint-all` | Passed: 1,005 ERB files, no errors. |
| Direct `bundle exec brakeman --quiet --no-pager --exit-on-warn --exit-on-error` | Passed: zero warnings and zero errors. The repository wrapper failed its online latest-version check because no release response was available. |
| `bun run check` | Formatting, Oxlint, TypeScript verification/typecheck, and Knip passed. Redocly lint failed on existing `security-defined` errors at `openapi/shared/paths/api-v0-revocation-commands.yml`; the OpenAPI files were not changed. `bun run openapi:verify` passed. |
| `bun audit` | Passed with network access: no vulnerabilities among 183 checked packages. The same step inside `bin/ci` could not resolve the npm registry. |
| Full `bin/rubocop` | Failed with 173 offenses across 2,214 files in the already-dirty worktree; unrelated offenses were not broadly rewritten. |
| `direnv exec . bin/rails test` | Blocked before test execution: the test PostgreSQL socket at `tmp/sock/pg` returned `Operation not permitted`. |
| `direnv exec . bin/ci` | Failed overall. The repository-knowledge check found unrelated unresolved checklist links; test DB creation and Rails tests could not reach the test socket; JavaScript lint, RuboCop, network audits, Brakeman's online check, and smoke checks also failed as described above. |
| Rails development-server smoke on loopback | Puma started without a Vite server. Auth root and Visa discovery requests returned HTTP 500 because two development DB migrations are pending: `20261123161000_create_client_settings_passkey_enrollments` and `20261123161100_create_client_settings_passkey_candidates`. No migration command was run. Existing middleware logged `CREATE TABLE IF NOT EXISTS schema_migrations`; the log does not distinguish a no-op from table creation. |
| `RAILS_ENV=production bin/rails assets:precompile` with the dummy secret key flag | Blocked by the existing deliberate production boot guard: a production database provider is not configured. No provider default or bypass was added. |
| Scoped `git diff --check` | Passed for the task paths, including staged and unstaged changes. |

## Remaining acceptance limits

The full Rails suite, browser-level logout history journey, `bin/ci`, and production asset
precompilation are not verified. Rails behavior tests need the configured test socket; development
HTTP requests need the pending schema migrations handled through the authorized database workflow.
Production precompilation remains blocked until the production database provider is decided and
configured. The repository's accepted no-Inertia runtime contract is implemented, but the backlog
remains open for these verification gates.
