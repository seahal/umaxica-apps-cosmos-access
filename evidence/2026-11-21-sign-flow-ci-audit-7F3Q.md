# Sign-flow CI verification

Both runs used `direnv exec . bin/ci` against the local test databases. They ran sequentially
because the repositories share test database names. Both working trees contained other sessions'
changes, including staged and untracked files. The results describe the working trees as tested. No
clean-baseline comparison was performed.

| Repository | Revision                                   | Rails suite                         | Authentication invariant checks |
| ---------- | ------------------------------------------ | ----------------------------------- | ------------------------------- |
| Access     | `d569c25179c23ec161cf0d51f2679b45a2751629` | 5,956 tests, 99 failures, 16 errors | 21 tests, 1 failure             |
| Governance | `bbd6a43936df8b1ce24154a423e05fbe6e5961ee` | 7,831 tests, 34 failures, 29 errors | 18 tests passed                 |

Both CI runs failed. Access also reported unresolved documentation links, JavaScript style failures,
180 RuboCop offenses and a Brakeman version failure. Governance reported 49 RuboCop offenses, a Puma
advisory failure from Gem audit and a Brakeman version failure. Both passed Rails boot, ERB lint,
and JavaScript tests. The Access invariant failure concerned route naming. Governance Rails failures
included missing registration completion catalog data and a PostgreSQL function ownership error.
Those failures have not been attributed to a particular branch or local edit.

## Verified follow-up fixes

- Access `fe3d35066` checks for the `no-store` directive on Visa token rate-limit responses in both
  realms. `direnv exec . bin/rails test test/controllers/visa/oauth_token_rate_limit_test.rb` passed
  with 4 tests and 46 assertions.
- Access `e9d1de4e1` uses the registered `openid` scope in Base App and Org authorization resolver
  tests.
  `direnv exec . bin/rails test test/resolvers/oidc_authorize_request_resolver_test.rb test/controllers/visa/oauth_pushed_authorization_requests_controller_test.rb`
  passed with 43 tests and 579 assertions. The run includes rejection of missing state and nonce and
  of a disallowed scope.
- The commit hooks ran scoped RuboCop with no offenses for both fixes. Full CI has not been rerun
  after the two targeted corrections.

The owner deferred the reference RP verification. Live two-browser replacement at the App session
limit and independent review of Base logout recovery after Visa refusal remain open. This record
makes no conformance determination.
