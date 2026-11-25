# Codex Work Order: Accept OIDC Query Copies After PAR (Conformance Finding F4)

Prepared 2026-11-25 for Codex in `umaxica-apps-cosmos-access`. Acceptance testing is done
separately against the OpenID Conformance Suite; Codex implements and verifies locally only.

## Prompt

You are working in `umaxica-apps-cosmos-access`. Follow `AGENTS.md` and load every rule it routes
for this change before editing (at least: `generic/rails-change-discipline.mdc`,
`generic/controllers.mdc`, `project/controller-inheritance.mdc`, `generic/rails-concerns.mdc`,
`docs/architecture/method-visibility-and-concerns.md`, `generic/authentication-boundaries.mdc`,
`generic/absolute-rules.mdc`, `generic/no-silent-fallback.mdc`, `generic/fail-fast.mdc`,
`project/regression-guards.mdc`, `generic/testing.mdc`, `generic/no-test-only-code.mdc`).
Preserve all unrelated uncommitted work in the tree; do not commit.

### Problem

The OpenID Conformance Suite (FAPI 2.0 Security Profile Final, OpenID Connect variant,
`private_key_jwt` + DPoP) completes PAR successfully, then sends the browser to:

```
/oauth/authorize?client_id=…&redirect_uri=…&request_uri=…&response_type=code&scope=openid%20profile%20email
```

Visa answers `400` with "認証要求を確認できません。ログインを最初からやり直してください".
`BasePushedAuthorizationNavigation#par_navigation?`
(`app/controllers/concerns/base_pushed_authorization_navigation.rb`) accepts the authorization
request only when the query parameter names are exactly `client_id` and `request_uri`.

- OpenID Connect Core 1.0 section 6.2 (with RFC 9101 section 6.3) expects `response_type` and
  `scope` as query parameters even when the request is passed by reference, so OpenID Connect RPs
  send them next to `request_uri`; many also repeat `redirect_uri`.
- RFC 9126 section 4: the authorization server uses the pushed request; extra query parameters must
  not change it.

This stops 30+ FAPI 2.0 conformance modules before sign-in. Evidence and analysis:
`evidence/2026-11-25-oidf-conformance-run-K7Q2.md`, finding F4.

### Required behaviour

On the Visa App and Visa Org authorization start (both realms use the same concern):

1. Still require exactly one `client_id` and exactly one `request_uri`.
2. Additionally allow, each at most once, `response_type`, `scope` and `redirect_uri`.
3. When any of them is present, compare it with the pushed request bound to `request_uri`:
   - `response_type` must equal the pushed value (`code`);
   - `redirect_uri` must equal the pushed `redirect_uri` exactly (string equality, no normalisation);
   - `scope` must contain the same set of space-separated scope tokens as the pushed scope
     (order-insensitive, no duplicates, no empty tokens).
   A mismatch, a duplicate parameter, or an empty value is refused through the existing refusal path.
4. Every other parameter name stays refused, including the internal handoff references
   `cancellation_ref` and `switch_handoff` (`test/integration/acceptance_wu13_authorize_unrelated_params_test.rb`
   must keep passing unchanged).
5. After validation, only the pushed request's values are used. The query copies never change
   scope, redirect target, response type, PKCE, DPoP binding, nonce, state or any stored record.
6. Keep the existing order of checks: navigation/Sec-Fetch checks, browser binding (bootstrap and
   nonce), PAR consumption, admission. Do not consume or burn the `request_uri` before the query
   copies are validated, and do not let a refused request consume it. If the comparison needs the
   pushed row, read it without consuming, or validate inside the consumer before it marks the request
   used; choose the option that keeps single-use semantics intact and explain the choice.
7. The bootstrap step (`complete_pushed_authorization_bootstrap`, query `ticket` only) is unchanged.
8. No change to Discovery, PAR endpoint, token endpoint, client registration or ADR decisions.
   Do not add test-only branches, flags or client-ID special cases (in particular, do not special-case
   `oidf-conformance-*`).

### Tests (Minitest, through public request paths)

Add or extend controller/integration tests for both realms where the existing suites cover both:

- accepted: exactly `client_id` + `request_uri` (existing behaviour, unchanged);
- accepted: plus matching `response_type`, `scope` (same order and reordered) and `redirect_uri`;
- refused (400, `request_uri` still usable afterwards): mismatched `response_type`, mismatched
  `redirect_uri`, `scope` with an extra token, `scope` with a missing token, empty value for each
  optional parameter, each optional parameter duplicated, an unknown parameter, and the
  `cancellation_ref` / `switch_handoff` parameters;
- the existing `client_id`-only and `request_uri`-only refusals.

Name tests by behaviour; do not mock the code under test.

### Verification

Run the narrow test files you touched, the existing PAR/authorization tests
(`test/controllers/visa/org/pushed_authorization_navigation_test.rb`,
`test/integration/visa_authorization_start_boundary_test.rb`,
`test/integration/acceptance_wu13_authorize_unrelated_params_test.rb`,
`test/controllers/visa/oauth_pushed_authorization_requests_controller_test.rb`), then
`bin/rubocop` on changed files and `bin/brakeman --quiet --no-pager --exit-on-warn --exit-on-error`.
Report pre-existing failures separately from failures caused by this change
(`test/unit/jit/security/jwt/local_keyset_installer_test.rb:58` already fails without this change).

### Documentation

- Update F4 in `evidence/2026-11-25-oidf-conformance-run-K7Q2.md` only by appending a short
  "Implementation" note (files changed, tests run, results); do not rewrite recorded results.
- If an ADR or architecture document describes the exact `client_id` + `request_uri` query rule,
  update it in the same change. Repository prose stays English.

### Done when

- All required behaviour and tests above hold, the listed checks pass (apart from the named
  pre-existing failure), and the final diff contains no unrelated changes.
- Report: files changed, the single-use decision from point 6, test and check results, and anything
  left unverified.

## Acceptance (done separately by Claude, after Codex finishes)

1. Restart the development server and confirm Discovery still passes (Config OP, FAPI 2.0 discovery).
2. Rerun `fapi2-security-profile-final-happy-flow` in plan `5o1eJAUG8qbaV`: the browser must reach
   the Auth sign-in page instead of the `400` page.
3. Rerun the FAPI 2.0 modules that previously stopped at F4 and record each result in the evidence
   file. Modules that need sign-in wait for a working test account.
4. Confirm that a manual authorize URL with a mismatched `scope` or an unknown parameter still
   returns `400`.
