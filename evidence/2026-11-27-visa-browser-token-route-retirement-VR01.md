# Visa browser token route retirement verification

- Revision: `d29379d77dd7bae83888f7c098cb3bc9f725ba55`. Tests ran against the working tree with the
  retirement changes and pre-existing uncommitted changes, using local PostgreSQL test databases.
- AC-1 through AC-3: `direnv exec . bin/rails test` for the focused Visa browser-session, refresh
  rotation, logout, authorization, route ownership, and DBSC cases passed with 190 tests and 2,590
  assertions. The focused public-entrypoint documentation and DBSC route checks passed with 2 tests
  and 28 assertions.
- The broader run had 237 tests and 3,291 assertions with five failures. Four global
  public-entrypoint checks stopped at missing authentication-mode metadata on
  `Auth::App::StepUpAdmissionsController`. The Base APP passkey journey posted `identifier` to an
  Auth endpoint requiring `identifier_type` with the typed contact field and got 422. Both contract
  mismatches are present in the corresponding source at the stated revision.
- `direnv exec . bin/rubocop` for the 20 retained Ruby files changed by the retirement passed.
  `bun run check` passed, including OpenAPI lint and bundle verification. Neither OpenAPI bundle
  changed.
