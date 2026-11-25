# Visa DBSC root ownership and availability verification

HEAD: `72009faeee9c67eb0c73d704cbfe77223377d6f9`. Verification used an isolated
copy of the worktree including the uncommitted DBSC changes. Rails used disposable,
network-disabled PostgreSQL on a dedicated local socket. This work performed no shared DB
operations; T-5 through T-7 added no schema change.

- T-5. Rails controller and model tests passed with 48 runs and 517 assertions. App and Org
  bound roots refreshed with the current cookie without a renewal JWT and preserved the
  outstanding challenge through rotation. A historical Device Session marker neither added
  a proof requirement to a bound root nor converted an unbound root into a bound one.
- T-6. The DBSC availability invariant and feature registry tests passed with 6 runs and
  121 assertions. The availability invariant reported a failure when a synthetic ENV-based
  bypass was inserted in the isolated copy. The probe was removed and the final guard passed.
- T-7. The scoped Rails regression run passed with 262 runs and 2,304 assertions, with zero
  failures, errors or skips. It included the Visa registration, renewal, refresh, sign-in
  completion, logout, and CSRF suites; the final expanded invariant was rerun separately.
  RuboCop passed on all seven affected Ruby files. The updated docs, ADRs, and backlog
  reflect the owner decision and describe the outstanding browser checks.
- Windows TPM and the end-to-end external RP flow remain open. Chromium can omit the
  `iat` claim required by the current server verifier. The full schema drift gate was
  already open in the [earlier verification](2026-11-22-visa-dbsc-handoff-T4C8.md).
