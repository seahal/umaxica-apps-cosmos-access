# Vitest setup for Auth browser modules

- HEAD: a78de49b62ce2327765fdacb59208c3efc4cbee7 (uncommitted changes present, including unrelated package.json/bun.lock edits)
- Added devDependencies: vitest ^5.1.1, jsdom ^31.0.1 (bun add -d)
- Added `vitest.config.ts` (jsdom, include `test/javascript/**/*.test.js`, passWithNoTests)
- Added script `test:unit` = `vitest run`

## Observations

- `bun run test:unit`: "No test files found, exiting with code 0" (no tests yet; WebAuthn modules pending)
- `oxfmt --check vitest.config.ts package.json`: pass
- `bun run deadcode` (knip): no findings
- `bun run typecheck`: pass
- `bun run lint`: fails on pre-existing `app/javascript/application.js` (empty file in working tree, not touched by this change)
