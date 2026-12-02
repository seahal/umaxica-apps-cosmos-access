# Auth App ceremony regression checks

HEAD: `74fb23889174d30fb4ee2c61249a5975f142b777`.

The working tree included the uncommitted method Flow implementation, migration,
cancellation routing, regression tests, and unrelated edits.

- Focused Rails run against local PostgreSQL passed 32 tests and 450 assertions:
  Email Sign In, Email and Telephone Sign Up OTP, Sign Up signed Email answer,
  Auth cancellation, Toggle, and App Passkey verification.
- The full `bin/rails test` run earlier in this iteration finished with 6216 tests,
  39 failures and 4010 errors. Repeated fixture failures included a missing
  Operator step-up evidence reference; the run also preceded the focused Passkey fix.
  It is not a clean baseline or a pass for the whole project.
- Full `bin/rubocop` reported 15 offenses. Focused checks on changes in this iteration
  passed. `bundle exec erb_lint --lint-all` passed across 1028 templates.
- `bun run test:unit` passed 63 tests, including Passkey binding header transport.
- `git diff --check` passed. Browser verification through the RP, downstream Telephone
  registration coverage and concurrent method start coverage remain open.
