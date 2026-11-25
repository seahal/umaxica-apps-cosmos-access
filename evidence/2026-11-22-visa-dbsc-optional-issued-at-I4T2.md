# Visa DBSC proof with an absent issued-at claim

HEAD: `72009faeee9c67eb0c73d704cbfe77223377d6f9`. Tests used a copy of the
working tree with uncommitted changes and a disposable network-disabled PostgreSQL instance.

- The DBSC, browser refresh, CSRF and availability regression run passed with 111 tests and
  971 assertions, including App and Org registration and renewal without `iat`, expiry immediately
  before, at and after the boundary, and two concurrent renewal requests that issued exactly one
  cookie per realm.
- After adding the different-root challenge refusal, the browser-session request suite passed with
  25 tests and 444 assertions. The verifier input tests retained malformed and out-of-window
  `iat` coverage. The DBSC request tests retained exact audience and signature checks.
- RuboCop passed on six Ruby files. Scoped `git diff --check` passed.
- No migration was added and no shared database was used. Windows Chromium with TPM remains
  unverified. A build that also omits `aud` remains outside the accepted proof contract.
