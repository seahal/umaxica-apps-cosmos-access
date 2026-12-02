# Visa DBSC accepts unquoted Chromium fields (2026-11-30)

- HEAD: 74fb23889174d30fb4ee2c61249a5975f142b777 (branch `hotfix`)
- Relevant uncommitted changes: `app/values/dbsc_header_parser.rb` (`proof_value`,
  `session_id_value`), `app/controllers/concerns/sign_dbsc_registration_endpoint.rb` (parser
  calls and `dbsc.registration.refused` / `dbsc.verification.refused` with `error_code`),
  `test/services/dbsc/header_parser_test.rb`, `test/controllers/dbsc_controller_test.rb`,
  `docs/architecture/dbsc.md`, `docs/backlog/2026-11-10-dbsc-verification-experiments.md`.
- Browser: Chrome on the developer's Linux PC with DBSC flags enabled; exact version not recorded.

## Automated checks

- `bin/rails test test/services/dbsc/header_parser_test.rb`: 10 runs, 0 failures.
- `bin/rails test test/controllers/dbsc_controller_test.rb`: 21 runs, 0 failures (includes unquoted
  registration 201 then renewal 204, and refusal logging without proof material).
- `bin/rails test test/serializers/dbsc_header_serializer_test.rb`, `test/concurrency/visa_dbsc_renewal_replay_test.rb`: pass.
- `bin/rubocop` on the changed Ruby files: no offenses.
- `test/controllers/dbsc_header_boundary_test.rb` fails to load before and after this change
  (`observability_redactor` LoadError, then stale ActiveRecord assumptions); not addressed.

## Manual browser check (App, development)

Before the change, every `POST /dbsc/session` on Visa App returned 422 (four times earlier the same day).

After the change, from `log/development.access.jsonl` and `log/development.log`:

1. Email sign-in completed; `POST /dbsc/session` returned 201 and `dbsc.registration.succeeded`
   was logged. Request headers: `Secure-Session-Response`.
2. After the 10-minute DBSC cookie TTL, renewal ran three times. Each run was
   `POST /dbsc/session` 403 (`dbsc.challenge.issued`) followed by 204. Request headers:
   `Sec-Secure-Session-Id`, `Secure-Session-Response`.
3. No `dbsc.registration.refused` or `dbsc.verification.refused` events appeared.

Org realm and Windows TPM were not checked.
