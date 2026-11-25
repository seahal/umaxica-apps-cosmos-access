# Base App Stays Signed In While Visa Appears Signed Out

Status: pending investigation. Information is incomplete; no cause is established and no change is
proposed. Owner: Access (Visa); the symptom is observed through Governance Base App.

## Observed on 2026-11-23 (development, Linux Chromium 158.0.8127.36 snap)

The observations below come from the Governance and Access development logs on the user's machine.
They are not reproduced under controlled conditions.

- Base App showed the browser as signed in while Visa showed it as signed out.
- Every Visa sign-in completion was followed by `POST /dbsc/session` returning HTTP 422. The day's
  log has no `dbsc.registration.succeeded` event. The response `error_code` is not logged.
- Step-up requests that Base App sent through Jump were answered with `error=login_required` at
  07:54, 08:00 and 08:20 UTC. The 07:54 request came about seven seconds after a Visa sign-in.
- At 08:20 UTC, Base logout reached Visa `GET /oidc/logout`, which refused it with
  `oidc.logout.entry_refused` and reason `missing_access_token` (HTTP 403).
- The Visa session behind that Base session (one `sid`) was not revoked at that point. Base received
  its Back-Channel Logout only at 08:21 UTC, when a new Visa sign-in replaced it.

## Reproduced on 2026-11-23 in Firefox (development, private window, no DBSC)

The owner ran the steps by hand. The times are UTC and were matched against the Governance and
Access development logs.

- 08:37:04: Visa sign-in through Base App completed. `GET /edge/v0/token/check` returned
  `authenticated: true` with DBSC `binding_method: "nothing"` and `status: "nothing"`. The two Visa
  cookies expired at 08:42:04 (five minutes) and on 2026-12-23 08:37:04 (30 days). The owner read
  the expiry values; the names were inferred from the lifetimes (access and refresh).
- 08:39: a step-up from Base App returned `error=login_required`, while the access cookie was still
  valid. Visa received the request through a Jump return (`jump_return.accepted`), redirected it to
  itself, and refused it on the second request. The second request loaded no Visa root. A direct
  `GET /edge/v0/token/check` at 08:41 still returned `authenticated: true`.
- After 08:42:04: `GET /edge/v0/token/check` returned `authenticated: false`. The Base App
  dashboard still opened, and another step-up returned `login_required`.
- 08:45: Base App sign-out handed the browser to Visa `GET /oidc/logout` with an ID Token hint.
  Visa refused it (`oidc.logout.entry_refused`, reason `missing_access_token`) and showed a
  forbidden page. The Base App sign-out request wrote nothing. When a hint is present, Base App
  leaves the local session for Visa to end (Governance
  `app/controllers/concerns/oidc_rp_logout_launcher.rb`), so the Base App session stayed active.

Conclusions from this run:

- The symptom does not depend on DBSC or on Chromium. Visa appears signed out five minutes after
  sign-in in Firefox as well.
- A step-up through Jump failed even while the Visa access cookie was valid. A direct Visa request
  at the same time was authenticated.
- After the access cookie expires, the user cannot sign out of Base App through Visa.

## What the code shows

- Visa treats a browser as signed in only when it presents a valid access cookie
  ([session resolver](../../app/controllers/concerns/op_browser_session_request.rb)). Visa auth
  cookies are `SameSite=Strict`
  ([cookie options](../../app/controllers/concerns/authentication_cookie_service.rb)).
- No product caller for `POST /edge/v0/token/refresh` was found
  ([open question U-2](../../specs/visa-dbsc-completion/spec.md#implementation-decisions-and-remaining-questions)).
- Base App keeps its own session for up to one hour, independently of Visa. It ends that session
  only on a Base sign-out, a Visa Back-Channel Logout, or expiry. An absent Visa cookie is not a
  revocation and does not trigger a Back-Channel Logout.
- The documented DBSC registration mismatch matches the 422 responses: Chromium sends an unquoted
  JWT in `Secure-Session-Response`, and Visa accepts only a quoted Structured Field String
  ([DBSC experiments](2026-11-10-dbsc-verification-experiments.md#pending-chromium-request-header-format)).

## Candidate explanations

1. Supported by the Firefox run: the Visa access cookie lasts five minutes and nothing renews it,
   so Visa appears signed out in any browser after that time.
2. Unverified: requests that reach Visa through Jump (`jump.umaxica.net`) are cross-site. The
   browser therefore omits the `SameSite=Strict` cookies, even after Visa redirects the request to
   itself. This fits the 07:54 Chromium refusal and the 08:39 Firefox refusal, but Firefox request
   headers were not captured.
3. Not the cause of the signed-out state: the DBSC 422 is Chromium-specific, and Firefox showed the
   same symptom without DBSC.

## Information still needed

- The request headers (cookies sent or omitted) on the Jump return to Visa `/oauth/authorize` and
  on its self-redirect, in Firefox and Chromium.
- Why some step-ups through Jump succeeded in the earlier Chromium logs while others returned
  `login_required`.
- The `error_code` in the Chromium DBSC 422 response body. This is needed for the DBSC item, not for
  this symptom.

## Related items

- [Should Visa retain an OP browser session?](2026-11-22-visa-op-browser-session-policy.md)
- [Base logout recovery after Visa refuses the request](2026-11-21-base-local-sign-out-after-visa-refusal.md)
- [DBSC verification experiments](2026-11-10-dbsc-verification-experiments.md)

Do not resolve or implement this item until the missing information is collected.
