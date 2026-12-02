# Logout Sequence

Visa is the OpenID Provider (OP) for APP and ORG. User-approved Base, Core, Warp, Palm and other RP
registrations remain external clients; their callbacks, host-only cookies, browser sessions and
completion routes belong to their own repositories. Access exposes no local RP session or callback
surface.

## RP initiation

An authenticated RP accepts `POST /sign/out` with CSRF protection. A separated RP cell resolves the
local session from its verified access credential, captures only the Refresh cookie whose `sid`
matches that session and its access JWT, and commits local session revocation first. A local commit
failure returns 503 before reporting sign-out. The RP then clears its own cookies, resets its local
session, stores a one-use notice bound to its surface and a random `state`, and sends the captured
Refresh Token to the registered Visa `/revoke` endpoint using the client's registered authentication
method. The request is bounded to two seconds and one network retry. Revocation failure does not
restore the local session; that grant remains bounded by its original expiry. No token enters a URL,
log or job payload.

The RP redirects to Visa with the registered `client_id`, exact registered
`post_logout_redirect_uri` and `state`; it does not need to persist or send an ID Token hint. This
starts the independent OP-wide confirmation. If the browser has no usable Visa session, Visa changes
no authority and returns directly to that registered RP completion. With an active Visa session, the
user can confirm stopping the OP device or leave it active. Either outcome leaves the initiating RP
locally signed out. Other RP sessions are not copied or stopped by the local logout.

The local RP logout controllers described in earlier implementation evidence were removed with the
surface reset. This sequence remains the contract for external RP implementations; it does not
establish that an RP callback, logout launcher or shared-role authentication path exists in Access.

## OP request and confirmation

Visa accepts GET and POST end-session requests without changing authority. Because Visa root cookies
are `SameSite=Strict`, cross-site `GET` requests from external RPs do not carry the OP session
cookie. At APP and ORG entry, Visa verifies the hint's signature, issuer, audience, type and not-before time
(expiration alone does not reject a hint) and checks that the client and return URI match the
realm's registration. Invalid requests show a localized generic message in HTML; JSON retains the
protocol error details. Without a hint, Visa validates any supplied `client_id` and exact registered
return URI. On APP or ORG GET or HEAD, when the access credential cannot resolve a root, Visa can use a
visible browser refresh cookie to bind the current root, device and any matching grant. Visa
requires a matching refresh digest, an active root and a usable device whose current refresh
pointer names that root. The lookup makes no database or authentication-cookie writes. If no root is
visible, both realms retain the validated protocol request unbound and render an HTML confirmation.

A valid APP or ORG request stores the validated request metadata (source, client, hint `sid`/`sub` when
present, return URI, OIDC `state`, `ui_locales`, legacy return-region claim, and same-site device
context when visible) in the encrypted Visa Rails session (`SameSite=Lax`) and presents an HTML
confirmation. The session carries one pending request: a repeated request with the same validated
context can resume it, while a canonical GET with only `ri` and optional `lx` can render the stored
confirmation after its redirect. A distinct, validated APP or ORG protocol GET for the same registered
client can replace the pending request even if the hint has changed. Bound requests require
matching root, device and grant. A hinted replacement with a visible root requires a matching
grant. Other conflicts receive 403. A stale form cannot confirm the replacement because it lacks
the replacement nonce.

The same-origin, CSRF-protected confirmation POST receives the `SameSite=Strict` Visa root cookie,
resolves the current Visa device session, and performs the authoritative checks. For a hinted
request, Visa resolves the grant from the hint `sid` and requires it to belong to the browser's
current Visa device session and subject. With a refresh-cookie binding, this POST stages the
eligible Base APP logout operation and can use a new root only when the POST itself rotated the
bound root into that successor. A missing OP session or a foreign grant is refused
with 403. For a no-hint request without a usable OP session, Visa makes no authority change and
returns directly to the validated return URI with the original `state` (or renders an
already-signed-out page without a usable return). When a device was already bound at same-site
entry, a changed device is refused and an already-revoked device is reported as already signed out.
A valid confirmation stops every root row of that device's rotation lineage, writes one root stop
per row, stops their grants and revokes the device. Other device sessions remain active.

A rolled-back stop retains Visa cookies and the pending request and returns an error. An unknown
commit returns 503 while preserving them; retry rechecks the same device. Once the stop is known
committed, Visa clears its cookies and session. It redirects directly to the validated registered RP
return with the original state, including a no-hint request, or to its own one-use completion page
when there is no usable return. If notice storage fails after commit, Visa renders its signed-out
page directly. The browser response does not wait for Back-Channel Logout delivery.

## Completion and Back-Channel Logout

The RP completion accepts a live, one-use notice whose surface and state match and refuses an active
session, a replay or a mismatch. Visa's own completion also consumes a one-use notice and refuses a
reload. Both pages leave authority unchanged. A stale confirmation without a pending request is
refused; a repeat of a completed confirmation without a current session reports already signed out.

The OP stop transaction writes one durable Back-Channel Logout participant per stopped grant. Solid
Queue and the recurring sweep deliver after commit. Each RP receiver commits its replay receipt,
`sid` tombstone and matching local-session revocation before it answers success. Delivery does not
decide whether the OP stop committed. HTTP 200 and 204 acknowledge delivery; other responses follow
the retry or refusal policy. Discovery advertises session-aware back-channel logout, and the ID
Token and Logout Token use the grant public ID as `sid`.

## Boundaries and evidence

Visa refuses `logout_challenge` and owns its OP logout flow. Auth owns credential ceremonies, not RP
sign-out or browser sessions. Each external RP and receiver retains separate ownership of cookies,
sessions, routes and state. See [session management](logout-session-management.md),
[the OP host decision](../../adr/visa-op-host.md), and
[the separated-store logout decision](../../adr/first-party-sign-out-op-commit-and-backchannel-logout-for-separated-rp-stores.md).
Local checks do not establish production deployment or external RP delivery.
