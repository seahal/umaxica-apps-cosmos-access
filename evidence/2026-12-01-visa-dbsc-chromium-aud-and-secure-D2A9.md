# Visa App DBSC in Chromium 158: proof without `aud` and declared `Secure` (development)

- HEAD: 77701492ce349917d961d744925643fc428fc4b0 (branch `hotfix`). Uncommitted changes that
  affected the result: `app/lib/dbsc_proof_verifier.rb` (a proof may omit `aud`; a present `aud`
  must be a non-empty string equal to the endpoint),
  `app/controllers/concerns/sign_dbsc_registration_endpoint.rb` (declared cookie attributes derived
  from `auth_cookie_options`), Codex's 2026-12-01 DBSC registration changes, and related tests and
  `docs/architecture/dbsc.md`. Other unrelated uncommitted work was present.
- Browser: Chromium 158.0.8127.88 (Official Build), Linux, fresh `--user-data-dir`, with the main
  bound-session-credentials flag and the software-keys flag enabled. Times are UTC on 2026-11-30.
- Sources: `log/development.access.jsonl` and `log/development.log`. No cookie, challenge, proof or
  token values are recorded here.

## Before the changes

- 22:34:35: with a registration made earlier (declared attributes without `Secure`, actual cookie
  `Secure` over HTTPS), renewal ran `403` (challenge) then `204` seven times within one second.
  DevTools showed `auth_dbsc` as `Secure`, `HttpOnly`, `SameSite=Strict`.
- 23:10: with the main DBSC flag enabled in a fresh profile, registration returned `422`
  (`dbsc.registration.refused`, `missing_audience`): Chromium's proof carried no `aud`.

## After the changes

1. 23:23: email sign-in through Base App, `GET /oidc/result` `303`, then `POST /dbsc/session`
   `201` with `dbsc.registration.succeeded` (access log lines 20305-20306). A preceding `422`
   `inactive_root` was Chromium retrying an older registration offer just after logout stopped that
   root; refusing it is correct.
2. 23:36, after the 10-minute bound-cookie lifetime: opening `https://visa.umaxica.app/health`
   produced one `POST /dbsc/session` `403` with `dbsc.challenge.issued`, one signed `204`, and then
   the page `200` (lines 20312-20314). No further renewal followed.

3. Stale browser session id, 23:41-23:42: the test root (`client_tokens.id = 25`, created
   23:23:34 by the email sign-in above) was confirmed read-only as active, DBSC-bound and the
   device's current token, and only its `dbsc_session_id` was replaced with a random value through
   `bin/rails runner` on the development database. After deleting only `auth_dbsc` in DevTools,
   opening `https://visa.umaxica.app/health` produced one `POST /dbsc/session` `200` with
   `dbsc.verification.refused` (`stale_session_id`), and the page `200`. Two more loads of the page
   produced no DBSC request (access log lines 20315-20318). The development servers ran with
   `WEB_CONCURRENCY=1` after an out-of-memory kill; no configuration file changed.

## Other checks

- `bin/rails runner` against `DbscProofVerifier`: no `aud` and a matching `aud` pass; a wrong `aud`
  gives `audience_mismatch`; an empty or non-string `aud` gives `invalid_audience`; no `aud` with a
  wrong `jti` gives `challenge_mismatch`.
- `bin/rubocop` on the changed Ruby files: no offenses.

## Not covered

- Minitest: `test/controllers/dbsc_controller_test.rb` and `test/values/branch_coverage_easy_wins_test.rb`
  error while loading fixtures (`PG::ForeignKeyViolation` on
  `fk_op_app_grants_on_device_session_id`), also after `db:test:prepare`; pre-existing and
  unrelated to these changes. The added assertions have not run.
- Google sign-in with the main DBSC flag (Google was unavailable), the response body of the
  stale-session `200` (only the status and event were observed), the cookie-less registration path, Org realm and Windows TPM were not exercised.
