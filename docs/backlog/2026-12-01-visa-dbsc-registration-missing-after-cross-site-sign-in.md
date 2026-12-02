# Visa DBSC registration fails after a cross-site sign-in

Status: Implemented locally for Visa App and Org; owner Chromium checks are pending. Owner:
Access (Visa). Related:
[`2026-11-10-dbsc-verification-experiments.md`](2026-11-10-dbsc-verification-experiments.md),
[`2026-11-28-visa-op-session-invisible-on-cross-site-entry.md`](2026-11-28-visa-op-session-invisible-on-cross-site-entry.md),
[`2026-11-23-session-revocation-lifetimes-and-dbsc-hardening.md`](2026-11-23-session-revocation-lifetimes-and-dbsc-hardening.md),
`docs/architecture/dbsc.md`, `evidence/2026-11-30-visa-dbsc-unquoted-chromium-fields-D7Q4.md`.

## Observed on 2026-11-30 (UTC, development, Chromium with DBSC enabled)

From `log/development.access.jsonl` and `log/development.log`:

1. Google sign-in through an RP completed: `GET /oidc/result` `303` issued Visa root
   `client_tokens.id = 14` (access log line 20031).
2. The DBSC registration that followed, `POST /dbsc/session`, returned `422` with `db: 0.0`
   (line 20032) and logged `dbsc.registration.refused` with `error_code: record_missing`. Neither
   the refresh cookie nor the access cookie resolved a root.
3. No `dbsc_session_id` was ever written for root 14. The log has no `dbsc.registration.succeeded`.
4. While the RP-initiated logout confirmation page was open, Chromium sent four bound-cookie
   refreshes, `POST /dbsc/session` with `Sec-Secure-Session-Id` and `Secure-Session-Response`.
   Each loaded root 14 and returned `403` without `dbsc.challenge.issued` (lines 20078-20081). That
   matches `SignDbscRegistrationEndpoint#handle_bound_cookie_refresh` refusing when
   `token_record.dbsc_session_id` is blank or differs from the presented session id.
5. The logout itself completed, because the confirmation POST refreshed and then stopped the root.

The 2026-11-30 fix for unquoted Chromium header fields was verified only with an email sign-in,
where registration returned `201` and renewal `403` (challenge) then `204`. The case above is a
different failure.

## Inferences to verify

- Registration after a sign-in whose redirect chain crossed sites (the Google return) does not
  carry the freshly set `SameSite=Strict` root cookies. That is the same class of problem as the
  2026-11-28 entry. An email sign-in has no cross-site hop, which would explain why it succeeds.
- The session id Chromium presented came from an earlier successful registration, for example the
  2026-11-30 email sign-in. A `403` without a challenge neither renews nor ends that browser
  session, so Chromium retries.

## Impact

A root created by a cross-site sign-in is not bound to the device. DBSC theft protection does not
apply to it, and Chromium keeps sending refused refreshes.

## Resolution

Visa resolves both same-site and cookie-less registration from the signed proof's `jti`. The
registration challenge binds a 256-bit nonce to one root. Its stored digest expires after five
minutes and is consumed with the binding under locks. A supplied root cookie must match that root.
A stale browser session ID receives a 200 termination instruction without any cookie or challenge.
See the [DBSC architecture](../architecture/dbsc.md) for the protocol and primary sources.

## Owner Chromium verification

Use a disposable Chromium profile against the development Base App and Visa App. In
`chrome://flags/#enable-bound-session-credentials-software-keys-for-manual-testing`, enable software
keys and relaunch. Record the version from `chrome://version`. Open DevTools Network with
**Preserve log** turned on and filter for `dbsc/session`. If Chromium does not display its internal
requests in Network, use the development Rails access log for request statuses. Record times,
statuses, event codes and cookie/header presence only.

1. Start from the Base App sign-in page and complete Google sign-in. Confirm the Visa sign-in
   response offered registration and `POST /dbsc/session` returned 201. In
   `log/development.log`, find `dbsc.registration.succeeded` at the same time. Record whether
   Chromium sent the Strict access or refresh cookies on that POST.
2. Keep the profile and visit a Visa App page within the registered scope after the bound-cookie
   lifetime (10 minutes unless the root expires sooner). Confirm a 403 with a challenge and then a
   204 signed renewal. Record both statuses and only the presence of the challenge header.
3. Repeat steps 1 and 2 using email sign-in from a different disposable profile with the same flag
   enabled.
4. To check a stale browser session, keep the first profile and its successful DBSC registration.
   On the isolated development Visa instance, replace the registered root's DBSC session
   identifier with a new random identifier using the Rails console and the specific disposable
   test root selected locally. Keep its device, public key, credential and root cookies in place.
   Before the next navigation, delete only `auth_dbsc` (or `__Host-auth_dbsc`) for Visa App in
   DevTools Application > Cookies.
   Open a Visa page in the same scope. Expect one `POST /dbsc/session` with HTTP 200 and
   `continue: false`, event `dbsc.verification.refused` with code `stale_session_id`, and no
   challenge or Set-Cookie. Navigate to the same Visa page twice more and verify the stale session
   causes no further renewal. Discard that profile and revoke the disposable development session.
   Use a root already selected in the console as `root`; the one-off write is
   `root.update!(dbsc_session_id: SecureRandom.urlsafe_base64(24)); nil`.

Record the three outcomes in the
[verification record](../../evidence/2026-12-01-visa-dbsc-cross-site-registration-M7C2.md).
