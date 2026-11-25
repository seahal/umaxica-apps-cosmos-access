# Visa DBSC endpoint transition verification

HEAD: `72009faeee9c67eb0c73d704cbfe77223377d6f9`. Tests used a copy of the worktree with
the pending endpoint change and other uncommitted work, a network-disabled PostgreSQL
container, and a dedicated local socket.

- The scoped Rails suite passed with 128 runs and 1,147 assertions and zero failures, errors
  or skips. It covered App and Org registration, sign-in completion, browser refresh,
  concurrent proof replay, header parsing, CSRF, and route and availability invariants.
- Both realms advertised the new endpoint. New registration returned 201 and the new
  `refresh_url`. The old endpoint refused registration without consuming the stored challenge.
- Renewal succeeded at each route with its exact audience. An audience for the other route or
  realm was refused without consuming the renewal challenge or replacing the cookie credential.
- RuboCop inspected 18 Ruby files with no offenses. Scoped `git diff --check` passed.
- No migration, shared database operation or deployment was performed. Old-route retirement
  requires the last old URL issuance cutoff and the expiry bound described in the architecture
  document. Chromium header compatibility and TPM verification remain pending.
