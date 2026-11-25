# Base Org PAR development public key check

- Access HEAD `2674bdcdd4cdf312976dec10dd9543db012a509d`.
- Governance HEAD `c1b771c62047458bd28237c59c89b93e59425d2d`.
- Both checkout worktrees had other changes. The checks used the current development environments
  loaded by `direnv exec .`.

A disposable Chromium session opened the Base Org entry and submitted sign-in. Visa Org returned
`401` at `POST /oauth/par` and Base stopped at `/sign/interruption`, before Auth or passkey
provisioning. Read-only registry checks showed an active Governance signer and no Access public-key
entry for the exact Org-specific kid used by that signer.

A separate Access Rails runner loaded the existing keyset plus the Org-specific alias of the
Governance public key through a process-local environment variable. The registry booted with global
kid uniqueness enforced, the public key matched, and the alias had no Access private key. The
existing assertion verifier then accepted a fresh Governance Org assertion and rejected a second
use. The replay receipt was absent after test transaction rollback.

A separate in-process development request reached the real Org PAR route and observed `201`, the
expected opaque reference shape, and an expiry in the 1–60 second range. That runner exited nonzero
during rollback after Rails instrumentation errors. The endpoint observation is not a clean
end-to-end test. Neither running web process nor any credentials or environment file was changed.
Org browser sign-in and logout remain unverified on the current deployment.
