# Auth App ceremony admission races and workspace checks

HEAD: `74fb23889174d30fb4ee2c61249a5975f142b777`.

The scoped Rails run used the local test database and passed 46 tests and
689 assertions, including Sign In and Sign Up Admission claim races. The
race test observed PostgreSQL blocking the contender before the winner
committed and verified the loser produced no second Flow.

The subsequent workspace check included Ruby formatting corrections and
parallel workspace changes. The repeated `direnv exec . bin/rails test`
could not start because the local PostgreSQL socket refused connections.
An earlier full run finished with 6216 tests, 39 failures, and 4010 errors;
see the previous regression evidence for scope. Neither run establishes a
clean full Rails suite on the current tree.

- `bin/rubocop` reported 18 offenses after scoped corrections. The offenses
  are outside the changed code lines.
- `bundle exec erb_lint --lint-all` passed across 1028 templates.
- `bun run test:unit` passed 63 tests.
- `git diff --check` passed.
