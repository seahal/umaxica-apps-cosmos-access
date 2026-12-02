# Org concurrent session limit TOCTOU race and normal session cap bypass

Status: Implemented and database-verified on 2026-12-01. Boundary and concurrency tests passed in
the combined Visa regression group (197 runs, 2,850 assertions). Baseline:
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

## Implementation

Org result finalization now always holds the Org subject advisory lock across the active-session
check and root/code creation, regardless of the pending-reservation feature flag. The regular
interactive issuance path refuses a new root once two ordinary Org roots are active. Replacing the
current browser root remains allowed, and the App branch is unchanged. Tests cover 0→1, 1→2, and
refusal at 2→3; a two-connection race test verifies only one concurrent completion can issue the
second session.
