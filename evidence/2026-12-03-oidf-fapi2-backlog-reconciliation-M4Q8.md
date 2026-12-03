# OIDF / FAPI 2.0 backlog reconciliation (2026-12-03)

- HEAD: `5a802c056e06a4abb0482b0879d42751852cd1d0`
- Uncommitted changes: the PAR query-state behavior, its regression test, the two authorization ADR
  amendments, and status updates on the six 2026-11-24 Visa App certification backlogs.
- Compared with `evidence/2026-11-25-oidf-conformance-run-K7Q2.md` and
  `evidence/2026-11-27-oidf-fapi2-happy-flow-P7K3.md`.
- The official conformance suite was not rerun.

## Code change

A browser authorization may carry one `state` query parameter.

- When the pushed request omitted `state` (stored as `""`), the query value is ignored. The
  authorization transaction keeps the empty state, so the relying-party redirect does not receive
  the outside value.
- When the pushed request stored a state, the query copy must be the same value. The comparison
  hashes both strings before `secure_compare`. Only the pushed value is stored.
- A disagreeing copy of `response_type`, `redirect_uri`, `scope`, or `state` is still refused
  without consuming the `request_uri`, and the error page names that parameter.
- `nonce` and every other query name stay refused.

This is the success path FAPI 2.0 Security Profile Final prefers for
`state-only-outside-request-object-not-used`. The 2026-11-27 run left that module in REVIEW on the
generic error page. ID Token claims were not changed.

## Commands

`bin/rails test test/integration/visa_par_query_copies_test.rb`

13 runs, 425 assertions, 0 failures, 0 errors, 0 skips.

`bin/rubocop` on `app/consumers/base_pushed_authorization_consumer.rb`,
`app/controllers/concerns/base_pushed_authorization_navigation.rb`, and
`test/integration/visa_par_query_copies_test.rb`. 3 files, no offenses.

The integration test loads no fixtures. Creating the authorization transaction and the admission
binding required the App and Org status reference rows (`OidcAuthorizationTransactionStatus`,
`AuthAdmissionBindingStatus`, `AuthCeremonySessionStatus`). The test now inserts those fixed ids
before each example.

## Not run

The hosted OpenID Conformance Suite, including module #22 after this change, the seven REVIEW
screenshots, Config OP, and any production-key rerun.
