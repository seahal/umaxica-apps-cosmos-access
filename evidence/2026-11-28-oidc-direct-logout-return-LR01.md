# Direct OIDC logout return verification

HEAD: `6a891335bb1d9c5b153b29738006c14f45844dce`. Checks used the working tree, including the
redirect change and pre-existing uncommitted changes.

- The focused Rails request, service, concurrency, and Chrome system suites passed (97 tests, 1,317
  assertions). They covered direct returns for APP/ORG, Base cancellation and stop, the registered
  non-production conformance RP, refusal of unregistered URIs, and the real cross-site confirmation
  flow on loopback TLS without a Jump fixture.
- RuboCop passed on the six affected Ruby files with `--cache false`. `git diff --check` passed.
- `test/security/invariants/forbidden_patterns_invariant_test.rb` reported 21 findings outside the
  changed files. Twenty flagged lines are present at HEAD. The remaining line was already in the
  working tree outside this change. The new direct return matches the existing narrow allowlist
  entry. Neither the guard nor its allowlist was changed.
- The restricted shell could not connect to the test PostgreSQL socket. The successful Rails run
  used the repository's `direnv exec .` setup with local test service access, `PARALLEL_WORKERS=1`,
  and the installed Playwright CLI and Chrome.

No deployment or live OpenID Foundation conformance run was performed.
