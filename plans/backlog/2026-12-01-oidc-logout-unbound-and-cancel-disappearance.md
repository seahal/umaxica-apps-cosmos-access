# OIDC Logout: Unbound State and Missing Cancel Button on Expired Access Token

Status: implemented. See the verification record for coverage and remaining browser checks.

## Observed Symptom

On `https://visa.umaxica.app/oidc/logout?ri=jp`, the **Cancel** button intermittently appears and disappears even while the user is still signed in at the OP/RP.

## Root Cause Identified on 2026-12-01

1. **`GET /oidc/logout` does not refresh the OP session**
   - File: `app/controllers/concerns/sign_oidc_logout.rb` (`oidc_logout_entry_root`, lines 154-159)
   - For `app` `GET`/`HEAD` requests, `oidc_logout_entry_root` intentionally avoids `current_session` (so GET does not rotate refresh tokens or clear cookies) and instead calls `resolve_op_browser_session(extract_access_token(AuthenticationCookieName.access)).root`.
   - When the short-lived OP access-token cookie has expired—even if the OP refresh token and DB session (`ClientDeviceSession` / `ClientToken` / `OpAppGrant`) are still active—`oidc_logout_entry_root` returns `nil` without querying the database (`db: 0.0ms`).

2. **Unbound staging hides the Cancel button**
   - File: `app/controllers/concerns/sign_oidc_logout.rb` (`oidc_logout_cancel_label`, lines 252-258; `oidc_logout_operation_model`, lines 282-287)
   - View: `app/views/visa/app/oidc/logouts/show.html.erb` (lines 11-17)
   - Because `root` is `nil`, `grant` cannot be resolved, so `pending.grant_public_id` is `nil`.
   - `oidc_logout_operation_model` requires `grant_public_id.present?`, so `oidc_logout_cancel_label` returns `nil` and the Cancel button is omitted.
   - As a result, whether Cancel appears depends on whether the short-lived OP access-token cookie was recently refreshed (e.g., via DBSC or another `current_session` endpoint) or has expired.

3. **Secondary effect: `403 pending_request_mismatch` for 5 minutes**
   - When the user leaves the unbound confirmation page without Cancel, the pending request remains
     in `session[:oidc_logout_request]` for five minutes. A subsequent RP attempt in this window
     returned 403 with the `oidc.logout.entry_refused` reason `pending_request_mismatch`.

## Evidence from 2026-12-01 Local Logs

- `log/development.access.jsonl` lines 19842-19843: `GET /oidc/logout` returned `302` -> `200` with `db: 0.0ms` (unbound confirmation page, no `POST /oidc/logout/confirmation`).
- `log/development.access.jsonl` lines 19854-19855 and 19887-19888 (`log/development.log` lines 96416 and 99574): subsequent `GET /oidc/logout` attempts returned `302` -> `403` (`pending_request_mismatch`).
- During the same window (`03:35` - `03:40 JST`), `op_app_grants.id = 5` (`device_session_id = 4`, `client_tokens.id = 10`) was still active and succeeding on `POST /oauth/token` (`200`) and `POST /dbsc/session` (`204`).

## Decision and implementation

APP GET and HEAD can bind the current root and matching grant using a visible refresh cookie.
The lookup checks its verifier, active root, usable device and current-root pointer. It stages the
binding in the Rails session. The protected POST still owns rotation, operation creation for this
binding, Cancel and authority changes.

A distinct validated APP protocol GET for the same registered client replaces an unbound request
with a new confirmation nonce. A bound request can be replaced only with the same root, device
and grant. A visible root with a mismatched hint cannot replace the pending request.

The retained access log confirms the 403s but omits the request and pending fields needed to
identify which replacement condition failed in the live browser. The previous replacement
predicate rejected an otherwise valid retry when the hint SID or subject changed. The regression
test exercises that scenario.

See [local verification](../../evidence/2026-12-01-visa-logout-read-only-binding-K8R4.md).
