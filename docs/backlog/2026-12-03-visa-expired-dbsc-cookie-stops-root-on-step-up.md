# Expired DBSC cookie stops the Visa root during Step-Up

Status: Decided and implemented on 2026-12-03 (option 1). Verification:
`evidence/2026-12-03-dbsc-missing-cookie-reauth-K7P2.md`. Owner: Access (Visa). Related:
[`2026-12-01-visa-dbsc-registration-missing-after-cross-site-sign-in.md`](2026-12-01-visa-dbsc-registration-missing-after-cross-site-sign-in.md),
[`2026-11-23-session-revocation-lifetimes-and-dbsc-hardening.md`](2026-11-23-session-revocation-lifetimes-and-dbsc-hardening.md),
`docs/architecture/dbsc.md`.

## Observed on 2026-12-03 (UTC, development)

The owner added an email from Cockpit Base App (`/identity/emails`) and was signed out to
`https://www.umaxica.app/sign?ri=jp&target_link_uri=%2Fdashboard`.

From the Access and Cockpit `log/development.log`:

1. About 14:03, `POST /dbsc/session` registered DBSC for root `client_tokens.id = 8`. Its
   `client_token_dbsc_credentials.expires_at` was 14:13:14 (`DBSC_COOKIE_TTL = 10.minutes`).
2. A later rotation moved the credential to root 9 through `transfer_dbsc_authority!` without
   extending `expires_at`.
3. Chromium sent no further `POST /dbsc/session` (bound-cookie refresh) before 14:24.
4. At 14:24:40 the Cockpit Step-Up (`settings_email_add`) reached Visa `authorizations#show`. The
   access cookie had expired, so browser refresh ran. `valid_dbsc_cookie?` returned false because
   the credential had expired, `verify_browser_refresh!` raised `RefreshRefused`, and
   `OpAuthorityStopCommitter.stop_root(cause: "risk")` stopped the root.
5. Cockpit received the Step-Up callback with `op_error`, then a `backchannel_logout`, and revoked
   `rp_sessions.id = 11`.

The owner's DevTools check showed no DBSC session or refresh requests, so this Chromium did not
refresh the bound cookie.

## Problem

`browser_refresh_binding_allowed?` treats a missing or expired DBSC cookie the same as a mismatched
one, and both lead to a risk stop. When the browser does not refresh the bound cookie, any action
that needs Visa about ten minutes after sign-in signs the user out. Step-Up is one such action.

## Decision

Option 1. A mismatched DBSC secret, refresh reuse and a DPoP mismatch still stop the root with cause
`risk`. A missing or expired DBSC cookie raises `RefreshReauthenticationRequired`: the refresh is
refused, cookies and the Rails session are cleared, and `stop_root` is not called, so no backchannel
logout is enqueued.

`transfer_dbsc_authority!` keeps the credential row, including `expires_at`. Rotation must not mint
a new cookie lifetime. The browser still has to refresh the bound cookie through
`POST /dbsc/session`. The earlier sign-out came from treating that unchanged expiry as theft, not
from the transfer itself.
