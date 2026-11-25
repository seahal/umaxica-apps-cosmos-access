# Refresh Token Rotation

> **Current boundary (2026-11-10):** Visa APP/ORG is the sole local Identity Provider, Authorization
> Server, and authority token issuer. Auth APP/ORG is the credential ceremony surface; it is not an
> RP or general session authority. Approved external RPs own their callbacks and browser sessions in
> their own repositories. Earlier local Base RP references are retired.

## Authority

Refresh token families are Visa authority.

Visa owns refresh-token issuance, browser-root rotation, replay detection, family revocation,
compromise state, DBSC/device binding interaction, explicit refresh endpoints, and audit. Standard
OAuth refresh reissues access tokens without rotating its refresh credential. Auth must not issue,
rotate, refresh, revoke, or list refresh tokens. It must not issue access tokens or downstream
tokens.

The OIDC token endpoint accepts both `authorization_code` and `refresh_token` grants. A refresh
request is bound to the registered client and its RP session, validates the active parent session,
scope, sender constraint and absolute session ceiling, and reissues tokens on the writing database
role. Standard OAuth refresh returns the existing refresh credential unchanged; browser-root refresh
rotation is a separate protocol. State-changing refresh-token and RP-session lifecycle decisions
select one uncached writer-database clock value after the required row locks are held, and pass that
value through the transition so activity, rotation, revocation, and expiry decisions do not mix
clocks.
The RP session stores the original `auth_time`, `acr`, `amr`, and OIDC nonce; refresh advances token
`iat` but never substitutes the refresh or exchange time for `auth_time`. Missing
authentication-event time fails closed. Replay and revoke outcomes remain scoped to the owning RP
session/family, and the project continues to accept the residual risk that already-issued
short-lived access JWTs remain usable until their normal expiry after session termination.

The three Visa OAuth token controllers bind their expected realm from the controller class
(`client`, `visitor`, or `operator`). Authorization-code exchange rejects a code whose stored realm
does not match that fixed endpoint binding before code consumption, rotation, or RP-session side
effects. Refresh exchange performs the equivalent check against the concrete RP-session class before
rotation: the resolver receives the controller-selected realm and queries only that surface's
writing database and RP-session class. It does not scan the other surface databases and then rely on
a later realm comparison. The request does not supply or select the expected realm.

For one Visa Root Session and one registered RP client, an authorization-code exchange may have at
most one non-retired RP Session. A second authorization-code request is rejected; it does not
replace the existing JTI, scope, refresh family, or session row. Revoked sessions remain occupied
until the latest Access JWT they issued is outside the configured verifier clock-skew window. The
maximum Access JWT `exp` is persisted monotonically on the RP Session before the token response is
returned. A legacy row without a recorded maximum is conservatively treated as not retired until a
separate migration/backfill decision establishes its history.

Browser-session revocation uses the same database lock order as exchange: it locks the parent Visa
Root Session first, then locks eligible child RP Sessions in ascending primary-key order before
recording the revocations. This prevents a revocation that already owns a child row from waiting on
the parent while an exchange owns the parent and waits on that child.

Initial refresh issuance, OAuth refresh processing, and RP-session revocation use the same
parent-before-child order. The refresh issuer locks the surface-local Visa Root Session before its
RP Session and performs activity, digest, sender-constraint, scope, and issuance checks while both
locks are held. An OAuth refresh cannot acquire a child-only lock and pass a revoke that has already
serialized on the parent. The RP-session model methods enforce the same boundary for direct callers;
issuance after the RP Session or its parent is no longer active is rejected before a refresh digest
is written.

Access-token reissue has a second issuance boundary after refresh validation: it reacquires the same
parent-before-child lock order, rechecks that the RP Session and parent remain active, and records
the monotonic maximum Access JWT `exp` before encoding and returning credentials. If revocation wins
that boundary, the response is rejected and no Access JWT is returned. The OAuth refresh credential
is unchanged by this operation; after revocation, later refresh attempts fail while the RP Session
remains inactive. This prevents a revoke/refresh race from issuing credentials after PostgreSQL has
committed the revocation.

RP-session-only revocation follows the same order on the writing connection: it locks the parent
Browser Session, then the targeted RP Session, and never revokes the parent or sibling RP Sessions.
OIDC token revocation and verified back-channel logout use this operation rather than directly
updating the child row. Back-channel logout records a successful RP-session revoke only after the
client-bound, surface-local lookup succeeds. A legacy UUID `sid` that identifies a Visa Root Session
remains on the existing parent logout primitive; it is not reinterpreted as an RP Session.

First-party browser RPs use the same child-only authority for their normal POST `/sign/out` flow.
The RP validates its host-bound Access/Refresh cookie pair against the registered client, resource
realm, RP Session `sid`, JTI, and subject before creating the logout handoff. It then revokes only
that RP Session and clears the RP cookies; it does not accept a Bearer header or a root Browser
Session cookie as a fallback and does not revoke the parent or sibling RP Sessions. GET sign-out
navigation remains non-mutating. Revoke and logout stop refresh and new Access JWT issuance, but an
already-issued Access JWT remains valid until its natural `exp` and verifier clock-skew boundary.

Logical authority moves now; physical storage may remain where it is. Existing sign-side tables,
models, services, controllers, namespaces, and tests do not imply sign-side authority.

The current implementation adds `oidc_access_token_max_expires_at` to each surface-local RP Session
table through three explicit migrations. Those migrations must be applied before token issuance is
enabled on a deployment; the application fails closed if the column is absent. The column is not an
Access JWT revocation list and is not read on ordinary bearer-request authentication paths.

## Legacy Namespace References

References such as `Sign::RefreshTokenService` are legacy namespace or storage implementation
details. They do not make Auth the refresh-token authority.

During migration, code may still live in sign-named modules or use sign-side physical tables. That
placement must be treated as compatibility implementation until the code is moved or renamed. The
authority decision is already Visa.

## Browser Root Refresh Rotation Contract

Browser-root refresh tokens are stateful records. A successful browser refresh consumes the
presented refresh token and returns a newly issued token in the same family.

Visa browser-root refresh rotation must:

- store verifiers only as digests;
- preserve a family identifier across rotations;
- issue a replacement refresh token atomically with access-token reissue;
- mark the previous token as rotated or retired;
- run on the writing role so row locks and mutation hit the primary database;
- keep access-token `jti`, protocol `sid`, and refresh-token family identifiers distinct;
- return refreshed access tokens to the default AAL1 context unless Visa policy explicitly says
  otherwise.

### Absolute Session Lifetime

Refresh-token expiry is an internal token lifetime. **Session Expires At** is the absolute session
lifetime ceiling: successful refresh rotation MUST NOT extend it. The current root-token schema has
no second timestamp: `discard_at` is initialized at session establishment, used to reject refresh
after that instant, and copied unchanged across rotation. Its user-facing meaning is therefore the
fixed session ceiling, never a sliding refresh expiry. OIDC usage rows retain their separate
`refresh_token_expires_at` internally, clamped to the root session ceiling. Newly issued Access and
Refresh Tokens also end no later than that ceiling. Logout scheduling, forced termination, or revoke
may end the session earlier. Reaching the ceiling invalidates refresh and authenticated session
resolution, so rotation cannot revive it. The implementation contract is covered by
`test/services/refresh_token_absolute_expiry_test.rb`,
`test/values/session_absolute_expiry_value_test.rb`,
`test/services/oidc/token_exchange_service_test.rb`, and
`test/integration/core_browser_api_boundary_test.rb`.

Successful refresh rotation remains internal to the user-facing activity history while its existing
Chronicle event is retained for audit. Replay detection is separately classified as a high-risk,
user-attention event.

Step-up freshness is not sticky across refresh. A refresh must not extend `recent_auth`, `sudo`,
`last_step_up_at`, or equivalent freshness.

## Browser Refresh

Browser GET/HEAD navigation does not refresh an authentication token, rotate a refresh credential,
or update session activity. Refresh remains available only through the existing explicit POST
protocol endpoint, subject to its surface, client, device-binding, and session checks. Auth remains
a credential ceremony service and does not issue or rotate Visa refresh tokens.

For a current, unrotated browser root, refresh checks idle expiry and any DPoP binding before
rotation. DBSC roots require an active binding, session identifier and matching unexpired DBSC
cookie. Legacy roots retain the existing pending-binding grace behavior; unbound roots require the
`nothing` binding status. DPoP-bound roots additionally require a verified proof whose thumbprint
matches the root or device binding. These are current-root checks; they do not decide whether a
previously rotated root was replayed.

## Replay And Compromise

Reusing an already-rotated refresh token is compromise evidence.

For browser-root refresh, the verifier digest is authenticated before taking the Device Session
then root-token lock. With both locks held, a root whose `rotated_at` is present is classified as
replay before idle, DBSC, legacy, unbound, or DPoP current-root checks run. The old root's binding
may already have moved to its replacement, so replay classification does not depend on that
historical binding still being present.

An authenticated replay stops the device session, every root and every grant attached to that
device. A separate device belonging to the same principal remains active. Idle-limit, binding, and
DPoP failures on the current unrotated root continue through the normal `RefreshRefused` path and
stop only that current root under the existing policy.

When replay is detected, Visa owns the response:

- reject the refresh;
- revoke or quarantine the refresh token family according to policy;
- update session compromise state;
- clean up or invalidate related device/session binding state when required;
- clear or invalidate affected access cookies;
- emit audit and security telemetry without logging raw verifiers.

Revoked or expired tokens remain invalid but do not automatically imply replay compromise unless
Visa policy classifies them that way.

## DBSC And Device Binding

DBSC and device binding are attached to Visa Root Session and refresh-token authority. Refresh
rotation must evaluate the expected device/session binding and reject mismatches according to Visa
policy.

Auth may execute credential ceremonies that help prove an actor or credential, but it must not use
DBSC/device binding to rotate refresh tokens or update session state.

## Downstream Tokens

Downstream tokens must be Visa-issued. `core`, `line`, and future downstream services must not trust
Auth-issued session, access, refresh, or downstream tokens.

Refresh rotation may result in new Visa access tokens or downstream-token eligibility, but Auth does
not mint those tokens.

### RP retirement and the remaining Access JWT window

Revoking an RP Session is PostgreSQL state and is serialized with Access JWT-expiry recording on the
RP-session row. Reissue is permitted only after the recorded maximum `exp` plus the configured 30
second verifier clock-skew allowance. The allowance is a verifier safety margin, not a promise that
an already-issued JWT becomes invalid immediately at revocation. A valid old Access JWT can
therefore remain usable until its natural `exp` (and the verifier's accepted clock-skew boundary);
the contract guarantees that a new session is not layered onto the same parent/RP while that window
remains.

This does not provide exactly-once external effects, retroactive cancellation of already accepted
requests, or a new per-request RP-session lookup for bearer authentication. Provider-side cookies,
long-lived connections, and external RP acceptance remain separate integration boundaries and must
not be described as fully retired until those consumers are verified.

OIDC connection rows use the authorization-code `issued_at` as the reconnect boundary. An
authorization code issued before `revoked_at` is rejected before Valkey consumption and cannot clear
the marker. A code issued after revocation is the explicit fresh authorization flow that may restore
the connection; the connection row is locked and checked again during recording to cover a
concurrent revocation.

OIDC token revocation is scoped to the RP Session identified by the token's `sid`, and the matching
client and `jti` are required. If no RP Session matches, revocation does not fall back to a parent
Visa Root Session. Parent-session termination remains an explicit logout or parent-scope operation;
an RP cannot revoke sibling RPs or the parent merely because it knows a parent `sid`.

Back-channel logout uses the verified logout-token audience as the client binding. Its `sid` is an
opaque, bounded identifier: the implementation accepts the URL-safe Nanoid used by RP Sessions as
well as the UUID values retained by legacy Visa Root Session bindings. A matching RP Session is
resolved before a legacy parent-session binding, and the logout primitive receives the concrete
matched class so revoking an RP Session cannot accidentally revoke its parent. A different client
cannot revoke a RP Session merely by presenting its `sid` to its own verified endpoint.

## Grace Window Decision

There is no Redis-backed JTI deduplication or short grace window today. Redis, Valkey, and other
cache-backed session-state stores are not the refresh-token authority.

Any future grace or overlap behavior must be DB-backed or otherwise explicitly accepted by a current
ADR, must preserve replay detection, and must have tests for concurrent reuse, stale-token replay,
binding mismatch, revoked-token handling, and compromise-state updates.

## Verification

Regression coverage should prove:

- Auth cannot issue or rotate refresh tokens;
- Visa rotates browser-root refresh token families atomically;
- browser-root replay revokes or quarantines the correct family;
- replay of a DBSC-bound browser root stops its replacement, device and grants without stopping a
  sibling device;
- OAuth refresh preserves its refresh credential, requires a valid DPoP proof, binds each new access
  token to that proof key, and enforces scope;
- device/session binding mismatch fails closed;
- refreshed access returns to default AAL1 context;
- downstream services reject sign-issued tokens.

Existing tests with sign-named paths or services are compatibility tests until the implementation is
renamed. They must not assert sign-side authority.

## Related

- `docs/identity/authority-boundary.md`
- `docs/security/session-token-authority.md`
- `docs/security/downstream-token-authority.md`
- `docs/security/cookie-domain-scope.md`

## Standard OAuth refresh (D-25 revision, 2026-11-20)

Confidential OAuth clients authenticate with `private_key_jwt` and present a fresh DPoP proof on
every refresh. The refresh credential remains bound to the registered client. Its value and expiry
are unchanged by refresh. Under the 2026-11-20 owner decision and RFC 9449 §5, the presented proof
key may differ from the grant's previous `dpop_jkt`; each new Access Token's `cnf.jkt` is bound to
the current verified proof key. A missing or invalid proof is rejected with `invalid_dpop_proof`.
An invalid DPoP nonce returns `use_dpop_nonce` with a fresh `DPoP-Nonce` response header.

When a refresh request includes `scope`, it must be non-empty, syntactically valid, a subset of the
grant's stored scope, and retain the required `openid` scope. The resulting Access Token uses the
requested scope. An omitted `scope` retains the grant's stored scope. Invalid or escalated requests
return `invalid_scope`. Database and connection failures during exchange return
`temporarily_unavailable` with HTTP 503; programming errors remain visible to application error
handling.

Visa checks the device, root and grant on the realm writer before issuance and builds the new
response under the same locks. An inactive root or grant, an expired refresh credential, or a wrong
verifier yields `invalid_grant`. No response is issued from a stale writer snapshot. The separate
Visa browser-cookie refresh continues to rotate and detect replay.

In separated RP cell processes `RpRefreshCommitter` resolves the opaque local session public ID in
the fixed cell store, refuses ended sessions, revoked bindings and disabled principals before
dispatch, and installs only a verified Access JWT whose issuer, client, realm, subject and sid
match, under the binding-before-session lock order and an installed-generation compare-and-set. No
row lock spans HTTPS. The token client bounds the whole HTTP exchange to two seconds within a
four-second dispatch budget.
