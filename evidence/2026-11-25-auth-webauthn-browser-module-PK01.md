# Auth WebAuthn browser module verification

Base: `a78de49b62ce2327765fdacb59208c3efc4cbee7`. Checks included the implementation diff
and other existing uncommitted changes in the shared worktree.

## Browser

`direnv exec . bun run test:e2e:rails 'e2e/rails/auth-webauthn'` passed 7 Chromium cases:

- App and Org sign-in returned the Auth handoff redirect after verifying a browser assertion.
- App and Org step-up returned the correct Visa continuation after verifying a browser assertion.
- Settings registration created exactly one credential despite a second begin event during a
  pending options request. The native POST returned the Base completion redirect.
- Telephone registration used actual admission, OTP verification, and birthdate forms before
  creating a credential. The native POST with Rails' PATCH override returned a 303 to sign-in.
- Failed authenticator user verification displayed the cancellation message and restored the
  begin control without a result request.

Successful results traveled as native form navigations. Chromium used matching localhost RP IDs;
Rails verified WebAuthn and the signed credential records. The Base API replied through the
isolated test adapter. The proxy checked the Auth server's continuation without contacting
external services. This run preceded the final scoping of the sign-in proxy stop.

The focused Chromium system test in `test/system/auth/ceremony_deadline_test.rb` passed 28
assertions with forgery protection enabled. It rejected a missing token, displayed the Rails
input error for an empty identifier, allowed retry after that error, and disabled retry after
the deadline.

## Controller and static checks

- Auth browser request security passed 12 tests / 98 assertions, including invalid or missing
  tokens, valid form and header tokens, and rejection of a cross-site request with a valid
  token. Settings used a real admission form and cookie-backed session. The same suite checked
  the Auth passkey pages' CSP.
- A combined focused Rails run passed 24 tests / 237 assertions across Auth ceremonies and
  static script guards. An independent affected-controller run that included the Visa CSRF
  boundary passed 24 tests / 167 assertions. The CSRF strategy and lifecycle invariants passed
  11 tests / 29 assertions.
- The App stale-page integration test passed 1 test / 89 assertions. The stale request did not
  change the current admission.
- `bun run test:unit` passed 61 tests in 5 files. It also covers history restoration without a
  live snapshot. `bundle exec erb_lint --lint-all` passed on 1,018 ERB files. Focused Ruby
  lint passed on the touched files checked during implementation.
- A Rails runner compiled all four import edges to fingerprinted URLs. A Rack probe obtained
  the compiled entry on Auth and confirmed that the production middleware class excluded Visa
  and unrelated assets. This did not exercise production boot or deployed edge routing.

## Full repository gate

`direnv exec . env PARALLEL_WORKERS=1 bin/ci` exited 1 in the shared worktree before the final E2E
changes. DB setup, Rails boot, JavaScript checks, and security audits (including Brakeman) passed.
The Rails suite could not load because an existing Visa invariant references the removed
`Visa::App::Api::V0::RevocationCommandsController`. The explicit invariant gate found a stale
Visa DBSC route assertion. The repository knowledge and Ruby style checks also reported existing
failures. These results do not establish a green repository-wide gate.
