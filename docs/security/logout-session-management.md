# Logout And Session Management

## Ownership

Visa APP and ORG own the local OpenID Provider, its sessions, and authority-stop decisions. Auth APP
and ORG own credential ceremonies; they do not own Visa OP session state. Access has no local RP
callback, RP session, or RP logout-completion surface. External RP registrations remain available
through Visa, while each external RP owner controls its own cookies, sessions, callbacks, and return
routes. A browser cookie on one host never authorizes mutation of another surface's session.

`OpAuthorityStopCommitter` is the realm-specific writer that stops OP roots and grants. The durable
stop has root, grant, cutoff and BCL participant children. Sign-out is not a persisted sign-out-flow
lifecycle. Visa uses a one-use presentation notice for its own completion page; it creates no
browser receipt. A separate session marker distinguishes a repeat of a completed confirmation from
an unrelated stale submission and cannot authorize a stop.

## Current-device logout

The current OP session is the browser's Visa device session and its root-token rotation lineage.
Because Visa root cookies are `SameSite=Strict`, cross-site `GET /oidc/logout` navigations from
external RPs do not carry the OP session cookie. In Visa APP and ORG, `GET` verifies the protocol
request and any supplied ID Token hint (signature, issuer, audience, type, client registration, and
exact `post_logout_redirect_uri`) without requiring a visible OP session, stages the validated
request in the encrypted Visa Rails session (`SameSite=Lax`), and renders the confirmation page. An
expired otherwise valid hint is accepted. Invalid HTML requests show localized generic HTML; JSON
responses retain protocol error details. On GET or HEAD, both realms first try the access
credential. If it does not resolve a root and a browser refresh cookie is available, they verify its
digest and require an active root, a usable device, and that device's current refresh-token pointer
to name the root. This lookup does not rotate tokens, write authentication cookies, or change
authority. A refresh-cookie binding and any resolved grant are staged only in the Rails session. For
eligible Base requests, this binding makes Cancel available, and confirmation POST creates the
logout operation. If the POST itself rotates the staged root, only the successor from that exact
rotation can complete the original binding after the device and grant checks.

The separate same-origin, CSRF-protected confirmation `POST` resolves the browser's current Visa
device session and performs the authoritative session and hint-binding checks. For a hinted request,
a missing OP session or a hint naming a grant from another device is refused with 403 without
changing authority. For a no-hint request with a registered client and exact return URI, if no
usable OP session is present at confirmation, Visa makes no authority change and returns to that URI
with the request state (or reports already signed out when there is no valid return). With a usable
OP session, confirmation stops each root in the device's lineage, all grants under it and the device
itself. Each root stop records cause `rp_initiated_logout`, scope `root` and no epoch cutoff. Other
devices and realms stay independent. Sign-out-all and revoke-other-sessions use their own explicit
operations.
ORG confirmation, refusal and completion responses use server-rendered HTML with explicit sign-out
translation keys, including when the hinted request began without Strict cookies.

Each Visa browser session holds one pending end-session request. Repeating the same validated
request context (source, client, hint `sid`, registered return URI, OIDC `state`, `ui_locales` and
legacy return-region claim) resumes the pending confirmation. The canonical redirect continuation,
which carries only `ri` and optional `lx`, renders the stored request. A distinct, validated APP or ORG
protocol GET for the same registered client can replace the pending request. The return URI and
any hint are validated for each request, so an abandoned unbound request can be replaced after an
RP sign-in changes the hint. A bound pending request requires the same root, device and grant.
A hinted replacement with a visible root requires a matching grant. The replacement confirmation form
carries a fresh nonce that the POST checks against the current session. Other conflicts receive
403 and retain the pending request. Concurrent cookie writes remain outside the per-tab guarantee.

A failed pre-commit stop retains the Visa credentials and pending request. An unknown commit retains
them and returns 503 so retry can re-read the same device. After a confirmed commit, the browser is
cleared and the result remains signed out even if later notice storage or redirect construction
fails. Solid Queue and the recurring sweep deliver BCL after commit; delivery cannot undo the stop.

## External RP logout contract

An external RP client may implement local-session-first sign-out: revoke the RP-local session and
its cookies, then ask Visa to revoke only the matching Refresh Token. A failed remote revoke does
not restore the external RP session; any remaining token is bounded by its original expiry. The RP's
completion route and one-use state handling belong to that RP and are not implemented by Access. If
the user leaves Visa without confirming OP-wide logout, the external RP may remain signed out
locally while the OP device and unrelated grants remain active.

Visa's APP and ORG `/oauth/revoke` leaves are protocol endpoints that inherit directly from
`ActionController::API`. They authenticate the registered client from the request body and bind the
submitted token to that client's own RP grant; browser cookies, Rails sessions, Origin and Fetch
Metadata do not authorize revocation. Visa authenticates each client according to its retained
registration. The endpoint retains a 20-per-minute source-IP limit before client authentication and
adds a 600-per-minute limit for an authenticated client. RP servers send sign-outs for many users
from a shared source IP, so the client limit allows short bursts of up to ten requests per second
while limiting a faulty or misused client; the source-IP limit remains the unauthenticated guard.
The ORG `/oauth/token` leaf remains on its existing browser-forgery-protected base and is a separate
unresolved protocol-boundary residual.

External RP logout controllers are outside this repository. The preceding RP behavior is a protocol
integration contract, not a description of current Access controllers.

## Back-Channel Logout receiver

Each registered external RP receiver is bound to its registered issuer and client. It validates the
Logout Token, then commits replay receipt, absorbing `sid` tombstone and matching local grant
revocation before returning success. A request cannot choose another receiver's issuer, audience or
surface. The Visa OP's durable participant is retried by Solid Queue and a recurring sweep after the
stop commits. HTTP 200 and 204 acknowledge delivery; other responses follow the retry or refusal
policy. Discovery advertises session-aware back-channel logout, and the ID Token and Logout Token
use the grant public ID as `sid`.

## Related contracts

- [Logout request and confirmation sequence](logout-sequence.md)
- [Visa OP and external client ownership boundary](../../adr/visa-op-host.md)
- [Separated-store OP commit and BCL](../../adr/first-party-sign-out-op-commit-and-backchannel-logout-for-separated-rp-stores.md)
- [Current sign-out acceptance requirements](../checklists/sign-out.md)
