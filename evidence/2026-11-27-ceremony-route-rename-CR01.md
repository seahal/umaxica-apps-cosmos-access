# Ceremony URL rename verification

Access HEAD: `d29379d77dd7bae83888f7c098cb3bc9f725ba55`. Cockpit HEAD:
`0ba421dae9c60a5dceb0a88b067ee726deac654d`. Verification ran against both uncommitted working trees,
including pre-existing changes.

- `git diff --check` passed in both worktrees. Ruby syntax checks passed for the checked route,
  policy, controller, and cache-control files. Targeted Access RuboCop passed (12 files).
- The standalone Access and Cockpit redaction checks passed for the new and retired URLs. Both paths
  remove the query and redact the confirmation reference. The retired path has no compatibility
  route.
- Access and Cockpit Rails tests stopped before executing. The first missing boot settings were
  `PUBLIC_AUTH_SERVICE_URL` and `PUBLIC_BASE_SERVICE_URL`, respectively. The expected test database
  and Valkey hostnames also did not resolve from this shell.
- Browser E2E was not run. The local Biome binary was unavailable, and `bunx` could not use its
  temporary directory in this environment.
- No deployment was performed. Access generates the new Base registration URL and Cockpit accepts
  it, so their rollout and rollback must be coordinated. In-flight requests using the retired path
  must restart from the registration or sign-in entry point.
