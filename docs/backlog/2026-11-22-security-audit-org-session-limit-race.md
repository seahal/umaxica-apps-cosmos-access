# Org concurrent session limit TOCTOU race and normal session cap bypass

Status: open (Medium finding from 2026-11-22 security audit). Baseline:
`eda79a9a2e3899f47aab3b547fb4e4d00a38e496` plus working tree. Related:
[`2026-11-21-org-fapi-session-capacity.md`](2026-11-21-org-fapi-session-capacity.md),
[`2026-11-20-app-session-limit-resolution.md`](2026-11-20-app-session-limit-resolution.md).

## Affected locations

- `app/operations/visa_app_oidc_authorization_result_finalizer.rb:131-151`, `181-206`
- `app/models/operator_token.rb:146-147`, `192`, `240-252`

## Observation

- In `OidcAuthorizationResultFinalizer#finalize_transaction!`, the `app` realm acquires a
  per-subject advisory lock (`resolution_model.lock_subject!(subject)`, line 138) and
  `finish_initial!` enforces `ClientToken::MAX_SESSIONS_PER_USER` (lines 194-205).
- For `org?`, `finalize_transaction!` skips subject locking
  (`return finalize_authorization!(...) if org?`, line 133), and `finish_initial!` skips the normal
  session cap (`return issue_result!(...) if org?`, line 185), proceeding directly to
  `OperatorToken.create!`.
- The only remaining guard is `OperatorToken#enforce_concurrent_session_limit` (lines 240-252),
  which runs an unlocked `COUNT(*)` against `MAX_TOTAL_SESSIONS_PER_STAFF` (3) with no database
  trigger or advisory lock.

## Risk

1. **Ordinary cap bypass**: An operator can establish 3 ordinary concurrent sessions without any
   race, exceeding `OperatorToken::MAX_SESSIONS_PER_STAFF = 2` (the 3rd slot is reserved for a
   temporary/restricted session).
2. **Concurrent issuance race (TOCTOU)**: Parallel Org OIDC sign-in completions for the same
   operator can both pass the unlocked `COUNT(*)` validation and exceed
   `MAX_TOTAL_SESSIONS_PER_STAFF` (3).

## Recommended remediation

- Acquire a per-subject PostgreSQL advisory lock on `OpBaseOrgRecord` around Org session-count
  checks and `OperatorToken.create!`.
- Enforce `OperatorToken::MAX_SESSIONS_PER_STAFF` (2) for ordinary Org sessions in `finish_initial!`
  (failing closed or invoking the decided Org session-resolution flow per
  `2026-11-21-org-fapi-session-capacity.md`).
