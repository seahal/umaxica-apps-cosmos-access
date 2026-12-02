# Visa App RP-initiated logout in Firefox and Chromium (manual, development)

- HEAD: 77701492ce349917d961d744925643fc428fc4b0 (branch `hotfix`). The working tree held unrelated
  uncommitted changes; none of them touched the logout path while these checks ran.
- Times are UTC on 2026-11-30 (2026-12-01 JST). Sources: `log/development.access.jsonl` and
  `log/development.log` on the developer's machine. Cookie, token and ID Token values are not
  recorded here.
- Purpose: extend the Chromium-only browser proof for App Option B in
  [`docs/backlog/2026-11-28-visa-op-session-invisible-on-cross-site-entry.md`](../docs/backlog/2026-11-28-visa-op-session-invisible-on-cross-site-entry.md)
  to Firefox.

## Firefox, 21:18 UTC

Signed in at Visa through Base App (Google), then signed out from Base App and confirmed on Visa.

- Access log lines 20071-20073: `GET /oidc/logout` `302` then `200` (`db: 0.0`), then
  `POST /oidc/logout/confirmation` `303` to `https://www.umaxica.app/sign/out/completion` (`db`
  86 ms).
- In the confirmation POST: the expired access credential was refreshed (root 15 rotated to root
  16), then root 16 was stopped (`user_token_status_id = 104`, `discard_at` set), an
  `op_app_authority_stops` row and its root target were written,
  `client_oidc_logout_operations.outcome` became `stopped`, and `OpOutboxDispatchJob` was enqueued.

## Chromium, 21:20 UTC

Same steps, started from Base App with `id_token_hint` and a registered
`post_logout_redirect_uri`.

- Access log lines 20076-20084: `GET /oidc/logout` `302` then `200` (`db: 0.0`), then
  `POST /oidc/logout/confirmation` `303` to the same completion URL (`db` 105 ms).
- In the confirmation POST: refresh then stop of root 17 (`user_token_status_id = 104`),
  `op_app_authority_stops` row, operation `stopped`.
- Side observation, not part of this check: while the confirmation page was open, four
  `POST /dbsc/session` returned `403`; recorded in
  [`docs/backlog/2026-12-01-visa-dbsc-registration-missing-after-cross-site-sign-in.md`](../docs/backlog/2026-12-01-visa-dbsc-registration-missing-after-cross-site-sign-in.md).

## Result

In both browsers the GET stayed read-only (`db: 0.0`), and the same-origin confirmation POST
carried the `SameSite=Strict` root cookies, refreshed, and stopped the Visa root.

## Not covered

- Back-Channel Logout delivery to Base App was not checked for these two runs.
- Cancel, abandoned confirmation, expired-access-token retry within 5 minutes, hint mismatch and
  ORG realm were not exercised.
- Browser versions were not recorded.
