# Visa DBSC development route cutover

HEAD: `72009faeee9c67eb0c73d704cbfe77223377d6f9`. The verification copy contained
uncommitted changes and used disposable network-disabled PostgreSQL over a dedicated socket.

- App and Org return 404 for the retired `POST /edge/v0/token/dbsc`. The request leaves the
  root and registration challenge intact. The canonical `POST /dbsc/session` registers and
  renews successfully. It refuses proofs addressed to the former path or the other realm.
- The DBSC controller, sign-in, refresh, routing and invariant suites passed with 128 runs and
  1,095 assertions, with zero failures, errors or skips. Scoped RuboCop and `git diff --check`
  passed.
- The [prior transition verification](2026-11-22-visa-dbsc-endpoint-transition-D5C9.md)
  describes an earlier working-tree state with a legacy renewal route.
- No migration, shared database operation or deployment was performed. Chromium header
  compatibility remains pending.
