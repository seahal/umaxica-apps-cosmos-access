# Access Hotwire removal verification

Revision: `a78de49b62ce2327765fdacb59208c3efc4cbee7` on `hotfix`, with the uncommitted
removal and other existing worktree changes present.

- `bundle check`: dependencies satisfied. The Gemfile declares none of the three removed gems
  directly. The lockfile still contains `turbo-rails` 2.0.23, `stimulus-rails` 1.3.4, and
  `importmap-rails` 2.2.3 through `mission_control-jobs` 1.3.1. The owner confirmed that Mission Control stays mounted and its transitive
  dependencies remain private to the engine.
- `bin/rails runner 1` and `bin/rails zeitwerk:check`: passed. A MessagePack initialization
  warning appeared during boot.
- Focused guard, routing, Visa layout, logout, and resolution tests: 83 runs, 1,067 assertions,
  no failures or errors.
- `bin/rails test`: the standalone retry stopped during loading on the missing
  `Visa::App::Api::V0::RevocationCommandsController` constant. A broader targeted run also
  reported route ownership and Auth ceremony failures outside the removed frontend wiring.
- `bin/rubocop`: 169 offenses across the worktree. The new guard's two style offenses were
  corrected before the final run.
- `bundle exec erb_lint --lint-all`: passed (1,017 files). `bun run check`: passed after
  deleting the orphaned test for the removed controller.
- `bun run test`: 3 passed, 3 failed. Failures reported browser `InvalidStateError`, a
  missing `Client` constant in an email fixture, and a public landing request returning 404.
- The Sprockets manifest was removed because Access serves assets through Propshaft. Four Auth
  Passkey views still carry the exact temporary hooks allowed by the source guard. Their
  removed browser behavior is intentionally not replaced in this cut.
