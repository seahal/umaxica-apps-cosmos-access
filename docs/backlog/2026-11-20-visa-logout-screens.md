# Visa: Logout Screens — Double Confirmation and Plain-Text Results (2026-11-20)

Owner: Access (`visa`). Codex handoff and go criteria:
[`plans/2026-11-20-visa-sign-out-handoff.md`](../../plans/2026-11-20-visa-sign-out-handoff.md).
Status: open; direction decided 2026-11-20, back-channel work deferred, result pages decided.
Related: [`2026-11-19-remove-inertia-rails.md`](2026-11-19-remove-inertia-rails.md) (NI-001),
[`2026-11-20-access-responsive-ceremony-design.md`](2026-11-20-access-responsive-ceremony-design.md).

## Screens at 2026-11-20

Visa renders browser screens only for OIDC RP-Initiated Logout, the same three on App and Org, all
through the Inertia page `src/pages/visa/{app,org}/oidc/logouts/show.tsx`:

1. Logout confirmation, shown for every RP logout request.
2. Logout completion ("signed out" with a home link).
3. Result pages: stop failure (500), RP logout indeterminate (503), already signed out (200).

Authorization never renders a screen; unavailable ceremonies answer with `render plain:`.

## Problem: the user confirms twice

`handle_oidc_end_session_request` in `app/controllers/concerns/sign_oidc_logout.rb` ends in
`render_oidc_confirmation_page!` whether or not a valid `id_token_hint` is present. First-party RPs
(Governance, Press, Sphere) already ask the user to confirm sign-out before launching to Visa, so
the user confirms once at the RP and again at Visa.

## Candidate (not decided; owner wants to discuss)

OpenID Connect RP-Initiated Logout 1.0: the OP SHOULD ask the user whether to log out, and MUST ask
when no `id_token_hint` is given or the hinted ID Token does not belong to the current OP session.

- Valid `id_token_hint` matching the current session: skip the confirmation, log out and return to
  the registered `post_logout_redirect_uri`.
- No hint, or a hint that does not match: keep the confirmation as the stopper against logout
  initiated by another site (logout CSRF).

Open points: whether each first-party RP sends `id_token_hint` on sign-out (unverified); whether any
case with a valid hint should still stop; how the ADRs `logout-ceremony-boundary.md` and
`logout-completion-boundary.md` ("reuse the shared confirmation") change.

## Decided: the final confirmation lives only at the OP (owner, 2026-11-20)

Standards checked on 2026-11-20: only OpenID Connect RP-Initiated Logout 1.0 (Final, 2022-09-12)
governs logout confirmation. The OP SHOULD ask the user whether to log out of the OP and MUST ask
when there is no `id_token_hint` or the hinted ID Token does not belong to the current session
(section 2; section 6 calls hint-less requests a denial-of-service risk). Without `id_token_hint`
the OP MUST NOT redirect to `post_logout_redirect_uri` unless it can otherwise confirm the target
(section 3). The spec leaves RP-side confirmation and the timing of the RP's local logout to the RP.
FAPI 2.0 Security Profile (Final, 2025-02-22), Back-Channel Logout 1.0 and RFC 9700 say nothing
about logout confirmation.

Decision: first-party RPs stop asking for sign-out confirmation; their sign-out control is a
CSRF-protected POST that launches to Visa. Visa shows the one final confirmation.

Visa also checks that the request really comes from an RP, and the check decides what the screen may
say and do:

- Valid `id_token_hint` (issued by Visa, `aud` is the requesting client, `sid` matches the current
  session, `client_id` matches when sent, `post_logout_redirect_uri` registered for that client):
  the request is the RP's. The confirmation names that RP and returns to its registered URI.
- No hint, or a hint that fails any check: the request is not proven to be the RP's. The
  confirmation does not name an RP, logout happens only on the user's explicit choice, and there is
  no redirect to `post_logout_redirect_uri` (completion page instead).
- `Referer` or `Origin` is not used as proof: browsers may omit them on a top-level redirect.

Decided (owner, 2026-11-20): cancelling at Visa stops the logout everywhere. The RP no longer clears
its local session before launching; it applies Visa's stop through a validated notification or an
authoritative status check, subject to the deadline below. Visa (the OP) is the first and only
authority for sign-out state: no RP, cookie or local flag outranks it, and an RP treats itself as
signed out only because Visa said so.

## Decided: result pages become plain text (owner, 2026-11-20)

The result pages in item 3 change to `render plain:` responses, consistent with the rule in
`DESIGN.md` that refusal and failure responses stay plain text. Only the confirmation (when it
remains) and the completion page keep an HTML screen in the Access layout. This also shrinks NI-001.

## Open considerations for the new sign-out direction (reviewed 2026-11-20)

Priority: items 2 and 4 come first; without them "Visa is the only authority" does not hold.

1. Earlier decisions to change. D-33 (2) ("the RP clears its cookies and session before
   redirecting") is reversed; update `adr/logout-ceremony-boundary.md` and
   `adr/logout-completion-boundary.md`. The accepted gap in
   [`2026-10-26-rp-grant-alive-after-cancelled-op-logout.md`](2026-10-26-rp-grant-alive-after-cancelled-op-logout.md)
   (D-188) disappears under this direction and can be closed when it lands.
2. Visa communicates stops by notification and authoritative status checks.
   - Delivery fails in development (`invalid_endpoint`,
     [`2026-10-27-backchannel-logout-unverifiable-in-development.md`](2026-10-27-backchannel-logout-unverifiable-in-development.md));
     production delivery to public RP addresses is unverified.
   - `OpOutboxDispatchJob` treats some failures as permanent. Apply the single-attempt contract
     below to logout deliveries.
   - The browser can return to the RP before the logout token is processed. The return page must not
     show a signed-in state: apply the completion rules below.
3. Where a cancelled logout returns. Decided (owner, 2026-11-20): the user goes back to where they
   started at the RP. When the sign-out control is pressed, the RP stores the current page in its
   own session. With a valid hint, Visa returns only through the registered
   `post_logout_redirect_uri` with `state`; the RP, still signed in, sends the user to the stored
   page. Visa never receives or follows an unregistered return URL (open redirect). Without a valid
   hint Visa does not redirect (section 3 MUST NOT) and the user stays on Visa.
4. Every stop at Visa must notify RPs.
   - With no usable OP session, `complete_no_hint_logout_without_op_session!` only redirects and
     sends no logout token.
   - Confirm that stops for other causes (`credential_change`, `administrative`, `identity_stop`,
     withdrawal, `revoke_others`, expiry) also emit back-channel logout.
5. What survives a stop. RP access JWTs live up to about five minutes plus 30 seconds of clock
   allowance
   ([`2026-11-18-security-review-session-expiry-and-revocation.md`](2026-11-18-security-review-session-expiry-and-revocation.md));
   enforce the Base deadline independently. Where refresh tokens exist, verify revocation by
   `OpAuthorityStopCommitter` in this flow.
6. Scope of a logout. Decided (owner, 2026-11-20): this browser only (the `root` scope); other
   devices stay signed in. The confirmation must say that every RP signed in from this browser is
   signed out.
7. Other points.
   - Expired ID Tokens are accepted as hints (`allow_expired: true` in
     `app/services/oidc_end_session_request.rb`), as the spec allows.
   - Apply no-store and scope browser cleanup as specified below.
   - The native RP (Palm): no back-channel receiver confirmed.
   - Org follows the same contract with its own issuer and root lifetime.
   - Other open tabs of an RP show stale pages until their next request.

## Owner decisions on notification and expiry (2026-11-20)

- Item 2, delivery form. Decided (owner, 2026-11-20): RP notification is Back-Channel Logout 1.0
  used as the webhook (Visa POSTs a signed `logout_token` JWT to each RP's registered
  `backchannel_logout_uri`), with `jti` idempotency; no custom webhook. Deferred: today the only RP
  is Base, so the back-channel direction cannot be verified across RPs. Implementation starts after
  Base's current implementation is confirmed sound.
- App and Org share the following owner decision and implementation contract.

## Bounded logout for Base App and Org (2026-11-20)

The owner requires one notification attempt per participant, no retries, and denial of every new
protected Base operation at or after 330 seconds from Visa's durable stop commit, even during a
partition. This covers browser and API reads and writes. Previously displayed content may remain
visible. Each new authorization decision, including deferred work acting on the session, checks the
deadline before releasing data or authorizing the effect. Base FAPI rejects refresh tokens and has a
separate local session lifetime. Access JWT expiry alone cannot enforce this contract.

### Status, time and recovery

- At login finalization obtain fresh Visa status for the exact realm, issuer, registered client and
  grant sid. Use a private HTTPS POST authenticated by a registered, replay-checked private_key_jwt,
  bound to the configured audience. Derive the client from its authentication. Check the grant
  belongs to that client and its root is live on the authoritative writer. Return minimal status,
  with no-store. A missing or foreign session gives no identity details. Do not log assertions,
  hints, session identifiers or state.
- Persist the positive confirmation in the Base realm database. Its deadline is the earliest of Base
  absolute expiry, known grant/root expiry and 300 seconds from Base's **request start**. Check
  local revocation and this deadline on every protected operation. At equality, coalesce concurrent
  checks for that session and require a fresh positive before granting access. Page views, timeouts
  and late responses cannot slide the deadline. Reject a response already past its deadline. Bound
  network waits and release database locks before network I/O.
- The remaining 30 seconds is the total timing uncertainty budget across clocks and failover. Never
  add it as grace. Use a common trusted clock for persisted deadlines across workers, bound elapsed
  waits monotonically, and discard confirmations on clock rollback, excessive uncertainty or an
  untrusted database promotion. Verify the 330-second ceiling with an independent elapsed-time
  measurement during failover.
- A verified stop notification or authoritative inactive result atomically records a terminal
  tombstone scoped to issuer, client and sid. Serialize its check with session creation and renewal.
  A delayed positive cannot override it. A missing, malformed or unavailable answer grants no new
  lease. On expiry return 503 without protected data or writes during uncertainty. Resume only on a
  fresh authoritative positive within the original Base lifetime. If recovery cannot establish
  continuity of stop records, fence affected sessions and require reauthentication.
- Claim the single delivery attempt durably before sending. A crash or unknown delivery outcome
  exhausts it, including a crash immediately before send. Disable job and transport retries for this
  notification. The receiver validates the signed logout token and applies revocation and replay
  bookkeeping atomically. Require sid for this browser-scoped profile. Duplicate valid deliveries
  succeed idempotently. Every stop cause must participate in the status guarantee.

### Confirmation and browser return

Bind Visa confirmation to the original realm, root and initiating grant sid. Recheck them under the
stop transaction on the CSRF-protected confirmation POST. Stop only that root and its grants. Bind
Base's one-use state to the initiating browser, original local session and safe local return path. A
stale return must never clear a newer login, including through a delayed Set-Cookie or broad
Clear-Site-Data response. Rely on server-side invalidation if safe browser cleanup cannot be
guaranteed. On completion bypass the positive cache and require a validated stop notification or
fresh inactive status. On uncertainty display an indeterminate result. On cancel preserve the
original session only while still authorized and return to its stored page. State alone proves
neither cancellation nor stop. The interoperable logout redirect follows completion of bounded
notification attempts for the participants. Merely enqueueing them is insufficient. If dispatch
completion cannot be established, show the local indeterminate result.

### Operation result and original session (owner accepted, 2026-11-20)

At the protected launch POST, Base stores a short-lived opaque state digest with the initiating
browser binding, local session identity, issuer, client, original sid and an allowed same-origin GET
destination. Drop unsafe targets and use the safe product landing page. Never replay a form. Bind
the return independently of the lifetime of the authenticated session so a verified stop can still
be displayed. A forged, expired, foreign-browser or previously consumed callback gets a neutral
response without the stored path or any credential changes.

Visa binds the verified request to the same operation (state digest scoped to realm and client),
original root and sid. Persist pending until a CSRF-protected user decision. Serialize cancel and
stop so the first committed terminal outcome wins. Commit stopped and the original root stop
atomically. An obsolete confirmation after root replacement cannot stop the replacement. Keep the
result readable through the Base return window. After expiry return unknown.

For verified requests, both browser returns carry the original state to the exact registered URI.
The cancellation return is a first-party extension. Base exchanges the browser state once for a
browser-bound local result record. Use the authenticated private Visa status check to obtain the
operation result and original sid status from one authoritative snapshot, bypassing cached active
answers. A scoped read of that record can be repeated after a timeout without replaying the
callback, restarting logout, renewing a lease or sending another notification. Limit retries and
lifetime. Recheck the current Base session and tombstone before choosing the destination.

| Verified evidence                                                       | Base response                                                                                                                                                                               |
| ----------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Cancelled, original sid active, same locally active session and browser | 303 to the stored safe GET. The destination performs normal authentication and authorization.                                                                                               |
| Cancelled, original session ended                                       | Explain that cancellation succeeded and the session ended separately. Offer the public sign-in entry.                                                                                       |
| Stopped, notification received or lost                                  | Persist revocation for the original sid and show the public completion screen. A contradictory active reading is an integrity fault: keep the sid blocked and show an indeterminate result. |
| Current Base session replaced, including another account                | Keep the new session and show a neutral session-changed result. Apply verified stops only to the old sid. Never disclose or redirect to the old account's page.                             |
| Verified stop for the original sid only, operation outcome unavailable  | Report that the original session ended. Leave the cause unconfirmed.                                                                                                                        |
| Pending, expired, disconnected or otherwise unconfirmed                 | Show an indeterminate public result. Offer a read-only recheck while the local record is valid. Preserve the 330-second stop bound.                                                         |

A stale response can arrive after a newer login even if the browser matched at request time. Return
handlers, including the redirect on cancel, must not emit authentication Set-Cookie, cookie deletion
or Clear-Site-Data that could overwrite the newer login. Include middleware session writes in
response-header tests. Use no-store and keep operation identifiers out of logs.

### Browser-return acceptance for both realms

Run each in App and Org in addition to AC1–AC4. Record these as pending until tested.

- R1. Cancel with the same live session. Restore its safe GET exactly once. Replay, wrong browser
  and an unsafe stored target never restore protected content without normal authorization.
- R2. Stop with and without notification delivery. A fresh stopped result revokes the old sid and
  shows completion. A verified notification alone confirms session end but cannot attribute cause.
- R3. Disconnect Visa on return. Show uncertainty, retain only a bounded recheck and deny protected
  operations by the existing deadline. After reconnect, read the original outcome without another
  stop or notification. An expired record stays unknown.
- R4. Re-login in another tab with the same or a different account before the old decision, before
  callback processing and after processing but before response delivery. Neither stop, cancel nor
  cleanup may change the new login or restore the former account's page under its identity. Verify
  the final browser cookie and a protected request. Concurrent cancel and confirm produce exactly
  one terminal outcome.

### Acceptance before rollout

Run each case independently for Base App and Base Org. All four are pending implementation and
verification.

| Case | Exercise                                                                                                                                         | Required observation                                                                                                                                                                                      |
| ---- | ------------------------------------------------------------------------------------------------------------------------------------------------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| AC1  | Stop immediately after a positive check, drop the notification, isolate Visa and attempt protected reads and writes across workers and failover. | Deny at lease expiry, including equality and time spent waiting. Zero protected admissions at or after stop + 330 seconds. No protected response body or write on 503. No notification retry.             |
| AC2  | Deliver a valid stop while an older positive status response and a login callback for that sid are in flight.                                    | Durable revocation wins in both arrival orders. Neither callback nor renewal can create or revive a usable session.                                                                                       |
| AC3  | Open confirmation in tab A, establish a new root in B, then submit A or deliver its old return last.                                             | Stale confirmation cannot stop the new root. The new login and its cookie survive. Another device and the other realm remain usable.                                                                      |
| AC4  | Cancel at Visa, then separately commit a stop and lose the response.                                                                             | Cancel returns to the original safe page with the still-active session. Unknown completion yields an indeterminate result until authoritative evidence arrives. Neither branch revives a stopped session. |

### Standards and submission gates

Validate issuer, audience, PS256 signature, iat, exp, event, sid and absence of nonce on logout
tokens. Verify exact registered redirect URI and hint/session binding before naming an RP or
redirecting. Keep unverified requests on Visa. A successful return follows notification attempts.
Single-attempt delivery is a deployment policy. Section 2.5 allows retransmission for recoverable
errors. The independent status check and 330-second bound are local guarantees.
[RP-Initiated Logout §§2–4](https://openid.net/specs/openid-connect-rpinitiated-1_0.html) and
[Back-Channel Logout §§2.4–2.8](https://openid.net/specs/openid-connect-backchannel-1_0.html).

Preserve FAPI client authentication, PAR, PKCE and sender-constrained tokens. The private session
check grants no OAuth tokens. Before submission select the actual OP/RP and FAPI certification
profiles, run their published conformance plans against the deployed configuration, retain results,
and exercise AC1–AC4 separately. The PS256-only owner decision conflicts with generic OIDC
Discovery's mandatory RS256 metadata support. Keep the generic OP certification claim out of scope.
OAuth 2.1 draft alignment alone supplies no certification verdict.
[FAPI 2.0 Security Profile](https://openid.net/specs/fapi-security-profile-2_0-final.html),
[OIDC Discovery §3](https://openid.net/specs/openid-connect-discovery-1_0.html#ProviderMetadata),
[OAuth 2.1 status](https://datatracker.ietf.org/doc/draft-ietf-oauth-v2-1/) and
[OpenID Foundation certification](https://openid.net/certification/).
