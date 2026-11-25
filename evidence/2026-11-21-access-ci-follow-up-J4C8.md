# Access CI after the sign-flow validation changes

Executed `direnv exec . env RAILS_ENV=test bin/ci` at Access revision
`0085f526667dab6bb3b57bf66d477da5b4ae1cd4` with unrelated worktree edits.
The run used the local Access test databases and exited 1.

- Database setup, Rails boot, ERB lint, dependency audits and authentication
  invariants passed. Authentication invariants ran 21 tests and 90 assertions.
- The Rails suite ran 5,977 tests and 40,963 assertions with 43 failures,
  six errors and zero skips.
- Repository knowledge, JavaScript style and tests, Ruby style (174 offenses),
  and Brakeman also failed.
- Compared with the earlier run at `b79ba61a4324e35e11b14c9111a99823cc22cd63`,
  45 failing test names recurred, 19 cleared and four appeared. Both runs
  used the working tree, so the comparison is not a clean-branch baseline.

The four new failures were the App and Org PAR context and pushed request
`max_age` lower-bound checks. PostgreSQL reports the existing integer CHECK
as `max_age >= '-1'::integer`. The application bound was already backed by
the database. The guard now recognizes that PostgreSQL representation.

The entire affected guard passed after the test change, with 33 tests and
33 assertions and zero failures, errors or skips:

```sh
direnv exec . env RAILS_ENV=test bin/rails test test/models/numericality_check_constraint_contract_test.rb
direnv exec . bin/rubocop test/models/numericality_check_constraint_contract_test.rb
```

Scoped RuboCop reported zero offenses. Full CI after the guard correction
and browser acceptance remain unverified.

## Full rerun after the guard correction

`direnv exec . env RAILS_ENV=test bin/ci` at revision
`c47db78a83e8abca93cf3f17dd000f867081b3bf` exited 1 on the local Access test
databases with unrelated worktree changes. Rails ran 5,981 tests and 40,989
assertions with 31 failures, six errors and zero skips. All 37 remaining
failing test names appeared in the prior run. Twelve names cleared, including
the four numericality checks. The authentication invariant gate again passed
21 tests and 90 assertions. Repository knowledge, JavaScript style and tests,
Ruby style (174 offenses), and Brakeman still failed. This run did not
exercise live browser or staging conformance.

## Full rerun with the Org stopped-root refresh regression

`direnv exec . env RAILS_ENV=test bin/ci` at revision
`186eca906b056550fc0835a2bc56d43dfd415bf4` exited 1 on the local Access test
databases with unrelated worktree changes. Rails ran 5,983 tests and 41,017
assertions with 32 failures, five errors and zero skips. The same 37 test
names failed as on the preceding full run. The authentication invariant
gate passed 21 tests and 90 assertions. Repository knowledge, JavaScript
style and tests, Ruby style (174 offenses), and Brakeman still failed.
Browser access was unavailable during this rerun.

## Brakeman gate diagnosis

The CI wrapper stopped at its scanner version gate (installed 8.1.0,
required 8.1.1). A separate diagnostic run using the installed scanner
(`direnv exec . bundle exec brakeman --quiet --no-pager --exit-on-warn
--exit-on-error -f json`) completed with four Format Validation warnings
and zero scanner errors. App and Org PAR context models each warned on
the HTTPS-prefix check for `issuer`. App and Org PAR receipt models each
warned on the HTTPS-prefix check for `original_location`. This diagnostic
does not establish a clean scan with the required version.

## PAR format validation follow-up

At `8d70a448f`, the installed Brakeman 8.1.0 diagnostic scan completed
with zero warnings and zero errors. The four PAR validators now check
the complete HTTPS URL shape rather than the prefix. The PAR consumer
and controller suite passed 38 tests and 634 assertions after the model
change. After the locale fix, the focused consumer suite passed two tests
and 33 assertions, including refusal of invalid receipt updates and
preservation of the previously stored redirect. The required scanner
version gate and full CI still need verification. The shared browser
host was unavailable on recheck.

## Full CI after PAR URL and locale corrections

`direnv exec . env RAILS_ENV=test bin/ci` at `1c80f05b8` exited 1.
Rails ran 5,983 tests and 41,035 assertions with 32 failures, five
errors and zero skips. The failing test names were identical to those
at `186eca906`. Authentication invariant guards passed 21 tests and
90 assertions. Repository knowledge, JavaScript style and tests, Ruby
style (171 offenses), and the Brakeman version gate remained red.
The run included unrelated working-tree changes, so the comparison
does not establish clean-branch attribution.
