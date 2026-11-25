# Front-end Coverage Below the 99% Threshold (2026-11-12)

Owner: Access. Status: superseded on 2026-11-23.

The React/Vitest source tree this item measured was removed with the Access frontend migration.
Its 99% Vitest coverage threshold and `bun run test:coverage` command no longer describe the
repository. Browser behavior remains under Playwright. Bun checks cover formatting, lint, type
checking, dead-code detection, and OpenAPI.

The measurements and observations below are preserved as historical context only.

The pre-push hook (`frontend-check`, `bun run test:coverage`) failed after commit `fbc9d138a`
(cleanup round 2): lines 93.97%, functions 92.4%, statements 94.08%, branches 87.44%, against a
99% global threshold. The commit was pushed with `--no-verify` (owner, 2026-11-12) so the work could
continue on another machine. Likely cause: the round 2 removal of `src/pages/{base,core,palm,warp}`
and their tests changed the covered/uncovered ratio.

The original follow-up was superseded by
`docs/backlog/2026-11-19-remove-inertia-rails.md`; no React/Vitest coverage target remains for
Access.
