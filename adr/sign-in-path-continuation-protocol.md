# Sign-in Path Continuation Protocol (Design D)

## Status

The owner approved the 2026-11-18 Base FAPI amendment below.

**Accepted (2026-10-23); amended for the Visa authorization result boundary on 2026-11-01.** Owner
decisions D-100, D-101, D-46, D-49, D-50, D-52 of the 2026-10 authentication cycle are implemented
by WU-12. The external Jump/Edge integration remains outside this repository.

## Context

Between the RP's sign-in start and the authentication page, and between authentication and the RP
callback, the browser crosses OP ↔ Auth relays (admission attach, Base/Visa confirmation,
redemption, result receipt). Today several of them are Continue pages that need a click, and some
are cross-origin POSTs that browsers send with `Origin: null` (observed 422s). The owner requires at
most three user steps, no relay page, no click and no JavaScript between them.

## Decision

1. **User actions are POSTs; system hops are GETs.** Every user decision (RP 続行, credential
   submission, Cancel, Switch) is a CSRF-protected POST. Every system hop after it is a `303` to a
   GET continuation endpoint, including the final OP result GET that creates the Root Session.
2. **The deviation from RFC 9110 §9.2.1 (safe methods) is accepted** under six conditions, all
   mandatory on every continuation endpoint:
   1. `Sec-Fetch-Mode: navigate` and `Sec-Fetch-Dest: document` are required; HEAD is refused.
      `Sec-Fetch-Site` is not checked, because a Jump hop makes it `cross-site` for every request.
   2. The host-only cookie browser binding is verified before the one-time record is touched.
   3. Consumption is atomic (existing Valkey CAS, PostgreSQL row locks and state columns).
   4. A repeat from the same bound browser returns the same next redirect, decided from PostgreSQL
      state; anything else is refused without consuming. The repeat window is issuance + 10 s
      (D-101); redemption opens no new window. A consumed or expired next-hop reference is never
      re-minted. The final result GET is never repeated: a repeat after the Root Session exists is
      an error, and recovery is the RP 続行 through the SSO path.
   5. Responses carry `Cache-Control: no-store` and `Referrer-Policy: no-referrer`.
   6. The final URL is clean (no reference left in the address bar).
3. **Carried codes live 10 seconds** (the Admission acceptance code and the result code, counted
   from issuance) once the relays are automatic; until then the existing 60-second acceptance code
   stays.
4. **Outdated browsers** are refused by `allow_browser versions: :modern`; requests without the
   Fetch Metadata pair are refused by condition 1.
5. Cross-surface navigation keeps going through Jump (D-52).

This is a UMAXICA protocol that borrows named properties of RFC 6749, RFC 9126 and RFC 9700 (short
single-use codes bound to the client/browser); it is not a conformance claim to any of them.

## Consequences

- The 2026-09-21 rule "GET never consumes" and the 2026-09-20 rule "the result is POST-only" in
  [Base/Auth ceremony boundary](base-auth-ceremony-and-seven-rp-boundary.md) are amended for these
  continuation endpoints only. Every other GET still consumes nothing.
- `docs/checklists/authentication.md` AUTH-1/AUTH-2 and
  `.agents/harnesses/rules/generic/authentication-boundaries.mdc` name this exception.
- A stolen live admission reference can still be attached first by a thief (denial of the victim's
  attempt); it cannot be confirmed, redeemed or accepted by the thief (D-51, AUTH-19).

## Verification

Per continuation endpoint: Fetch Metadata required, HEAD refused, binding checked before
consumption, CAS, same-browser repeat at 9 s / 10 s / 11 s after issuance, `no-store` and
`no-referrer`, clean final URL, foreign browser refused without consuming.

## Amendment to the September boundary text (2026-10-24)

This decision amends the 2026-09-21 Base-to-Auth admission transport amendment and the 2026-09-20
OIDC result transport amendment in `adr/base-auth-ceremony-and-seven-rp-boundary.md`. Those records
remain historical descriptions of the original POST handoff. The current Rails path uses the Design
D GET continuation resources on the Visa and Auth hosts; a browser navigation is the system hop and
the continuation itself performs the transaction-bound atomic step. User actions remain
CSRF-protected POSTs.

`docs/checklists/authentication.md` AUTH-1 and AUTH-2 and
`.agents/harnesses/rules/generic/authentication-boundaries.mdc` are the normative short-form rules.
They must be read with this ADR: the six conditions above apply to every Sign-in path continuation,
while unrelated GET requests still do not consume or mutate authentication state.

## Visa authorization result amendment (2026-11-01)

This amendment supersedes the final-result-GET behavior in Decision 1 and condition 4 above for the
Visa APP/ORG OIDC result, cancellation, switch, and silent-SSO continuations. Their GET endpoints
validate the browser binding and transaction, read the relevant handoff, and render a purpose-bound,
short-lived same-origin POST form. They do not consume the result, finalize a Root Session, cancel
or switch a transaction, issue an authorization code, or write Preference state. The existing
`Visa::{App,Org}::Oauth::AuthorizationsController#create` POST is the commit boundary: it validates
the Rails CSRF token, Origin/Fetch Metadata, signed purpose and expiry, then revalidates the browser
binding and transaction before performing the requested result, cancellation, switch, or silent-SSO
operation. Successful sign-in applies Preference only after authentication finalization.

The earlier Design D rules remain in force for the explicitly state-consuming Auth admission and
handoff continuations. A Visa display GET is not one of those consumption boundaries. Retries after
the Visa POST continue to follow the transaction's existing idempotency and one-shot result rules.
The final URL remains clean, and the GET response remains non-cacheable and referrer-safe.

## Accepted amendment (2026-11-18)

This amendment governs the Base FAPI scope described below.

For the Base FAPI journey, decision 5 permits direct HTTPS navigation between the fixed Base, Visa
and Auth endpoints. Base starts login and Auth receives credentials through same-origin
CSRF-protected user POSTs. Respond with 303 to GET. Use the page-specific script policy below.

Include Visa authorization GET alongside Auth admission and Visa result as consuming GETs. For this
journey this replaces the November 1 display/form rule for result and silent SSO. Require document
navigation Fetch Metadata, refuse HEAD, establish or check host-only browser binding before
consumption, consume atomically, enforce the following retry rules, serve no-store/no-referrer, and
finish at a clean URL.

At first authorization GET atomically claim the client-bound PostgreSQL PAR row by reference digest
with the transaction and browser binding. Before request_uri expiry (60 seconds from issuance), the
bound browser gets the original Location. Only this endpoint extends condition 4 beyond ten seconds.
A foreign browser is refused without consumption. Never mint a replacement Auth reference. If that
reference has reached its 10-second expiry before admission, the owner requires a fresh start at
Base, even during the 60-second PAR window. After admission the ceremony uses its own deadline. Auth
admission retains its existing retry rules. Visa result consumes the bound evidence and commits the
root and one code atomically. Refuse repeat after finalization. For prompt=none, validate the live
session on authorization GET and return success or interaction error directly to the registered Base
callback with 303. No relay form or user click is required.

Auth's passkey page alone may use a minimal inline script authorized by a fresh response nonce in
script-src. On explicit user action it calls navigator.credentials and places the result in the
same-origin credential form. The user submits the form. External scripts, eval, scripted redirects,
location changes and automatic submission are forbidden. A successful user POST navigates through
the server's 303. All other login pages send script-src 'none'.

Before any consumption on Visa authorization GET, Auth admission GET and Visa result GET, reject
speculative requests with Sec-Purpose indicating prefetch or prerender, including combined tokens.
Keep the existing navigation checks. Record Sec-Fetch-User on real Chromium, Firefox and Safari
redirect chains from both user POSTs, including intermediate continuations and retries. Decide
whether to require '?1' after those results; its absence alone is not a rejection today.

The November 1 amendment records the display GET and commit POST behavior but does not document the
original rationale for selecting it. For this Base FAPI journey, enforcing a separate POST would
require an extra user click or a dynamically submitted relay form. The owner requires server-driven
transitions without either. The consuming GET exceptions above restore those transitions while
retaining navigation, prefetch, binding, expiry and atomic-consumption checks.

### Cookie bootstrap on Visa authorization and Auth admission

An eligible GET with a valid existing host-only browser cookie proceeds directly. Only when the
cookie is absent, validate the request and deadline without consuming it. Set a random opaque
__Host- browser cookie (Secure, HttpOnly, Path=/, SameSite=Lax, no Domain) and return 303 to a fixed
same-host bootstrap completion route. Carry a short unpredictable ticket resolving to the original
validated request and expected cookie digest server-side. Bound its lifetime to the remaining parent
deadline. The completion GET verifies the echoed cookie and ticket, repeats navigation, prefetch,
expiry and client checks, then executes the same consuming operation. On missing, foreign or
duplicate cookies at completion refuse consumption and apply the terminal error contract below.
Never accept a caller-selected return URL. Do not add bootstrap parameters to the public OAuth
authorize request. Treat the ticket and its URL as sensitive. Expired Auth references require
restart. Visa result always requires its previously bound cookie. A new cookie cannot recover an
existing binding. Apply the 60-second same-browser retry rule from original PAR issuance. This
confirms possession on this host only. Fetch Metadata and the echoed cookie cannot prove that the
user started at Base.

The earlier theft/denial-only analysis applies to the internal handoff in its stated context. For
Base FAPI, disclosure of a PAR or authorization response also raises session-integrity risk.

### Bootstrap storage and terminal response (N-2/N-4)

Use four proposed tables. Visa App and Auth App use op_base_app.client_visa_bootstrap_tickets and
op_base_app.client_auth_bootstrap_tickets. Visa Org and Auth Org use
op_base_org.operator_visa_bootstrap_tickets and op_base_org.operator_auth_bootstrap_tickets. Each
holds one row per parent: parent_digest bytea PRIMARY KEY, ticket_digest bytea UNIQUE, cookie_digest
bytea (all SHA-256, CHECK length = 32 bytes), issued_at and expires_at timestamptz, status text
CHECK IN ('issued','spent'). All columns NOT NULL. Index expires_at. The parent key is the PAR
digest or exact purpose-bound Auth admission reference digest. Resolve only against the table's own
realm and purpose. Generate independent high-entropy cookie and ticket secrets. Expiry is the
earlier of parent expiry and issued_at + 60s (Auth admission at most 10s). Keep spent rows until
parent expiry to prevent reminting; run indexed cleanup every minute.

Issue once by unique parent insert before setting the cookie. Only the initial endpoint issues. At
completion recheck navigation and deadline, lock the ticket, compare cookie digests and spend the
ticket exactly once. On failure never advance PAR/admission or set an authenticated cookie. For
Visa, spend and parent claim commit together. For Auth transport outside PostgreSQL, spend first;
interrupted handoff restarts login and must never reissue a ticket. A missing response, second
bootstrap or used ticket cannot initiate another bootstrap. Cookie-present valid initial requests
continue under the original first-browser and one-use parent rules.

For Auth tickets define parent_digest exactly as SHA-256 of the bytes of the literal ASCII prefix
`reference:` followed by the original admission reference, matching OpaqueAdmissionStore's reference
index. On initial validation persist that binary digest and the validated parent transaction
identifier (Auth ticket tables: parent_transaction_id bigint NOT NULL referencing the local
authorization transaction). On completion a different worker loads this row by ticket_digest,
verifies cookie, realm, deadline and purpose, then spends it as specified above. The proposed
internal store operation accepts the persisted 32 bytes and selects the configured realm namespace
with key suffix `admission-reference:<lowercase hex digest>`. Digest those bytes only once at
issuance. Browser inputs cannot select a store key or a purpose.

At consumption, atomically check the pointer and primary payload are for authentication_handoff, the
configured actor/surface and this exact parent transaction, still issued and before the original
handoff deadline. Recompute the reference index digest from the payload reference and compare it to
the ticket's stored digest before changing state. Verify the primary key lies in the expected
namespace. Bind the parent transaction ID in the handoff payload at issuance and check it in the
consuming operation. Missing or inconsistent records refuse without advancing admission. A crash
after spending the ticket requires a fresh start. Acceptance: issue on worker A, complete on B using
only ticket and echoed cookie, admit once; a second completion, swapped pointer, wrong parent, wrong
realm or expired handoff admits nobody.

For the same parent, only the first committed bootstrap insertion may emit a cookie. A later request
finding that parent already claimed receives a local interruption with manual restart; it cannot
spend the winner's ticket or send an error callback for the winner's state. Its response must not
set or clear any cookie. For distinct parents already in flight with no shared host cookie, scope
the temporary __Host- binding cookie name to a server-generated unique attempt identifier. Select
that exact name from trusted transaction context through completion and result; scope
expiry/deletion to that name. Do not overwrite a shared cookie on a bootstrap redirect. This
isolates delayed Set-Cookie responses even when the requests could not be correlated before either
browser handle was echoed. Apply existing ticket expiry and admission limits. Test both response
orders, a late loser response after winner commit, and verify the winner's next request still
carries the expected cookie, produces one session and incurs no extra user action.

On failure, only a live trusted server-side parent with exact registered client, callback, state and
issuer authorizes a single 303 error return. Visa constructs the fixed error Location
(error=access_denied, original state and iss; login_required for silent missing session). For Auth
use only a Visa-prepared error destination bound to the original admission, revalidated against the
live registration. Unknown ticket, stale/unverifiable parent or destination: local 400, no Location.
Base terminates only a pending attempt whose state and slot handle both match. A missing cookie
gives a generic no-store error and leaves the attempt to expire. A fixed same-origin clean error
landing may follow. No automatic restart. With trusted context and cookies blocked there are at most
two redirects to reach Base from the initial affected endpoint: bootstrap completion then Base
callback. Verify via actual browsers including duplicate cookies.

## Accepted App switch amendment (2026-11-22)

App Visa `GET /oidc/toggle` is a consuming continuation under all six
Design D conditions, using direct HTTPS under the Base FAPI exception to decision 5.
It also refuses speculative navigation before reading the handoff. The Auth selection POST checks Rails CSRF, Origin,
Fetch Metadata, and the Auth browser binding before issuing a ten-second
handoff. It leaves the current Auth ceremony in place.

Visa checks the host-only browser binding and the exact source admission
before changing state. With the parent locked, it rechecks expiry and
first-page eligibility, cancels the former ceremony, switches its
admission, and issues a successor for the same parent. A retry of the
same handoff can return the same next redirect while its successor is
live and unconsumed. An expired, consumed, or competing continuation
cannot mint a successor. The final Auth selection URL is clean.


### App cancellation POST retries

Auth commits cancellation under the same parent → admission → ceremony locks as App
Switch. A concurrent request from the same original browser and ceremony can return
the committed Visa redirect within ten seconds of cancellation. It must match the
redeemed admission and the stored, valid handoff. Only the request that commits
cancellation resets Auth browser state. A switched or replaced admission cannot
cancel its former parent, and a replay cannot issue a new handoff.

## Accepted amendment (2026-11-25): Auth browser scripts are external

This amendment supersedes the inline-script exception for Auth's passkey page in the 2026-11-18
amendment above. Auth passkey ceremonies and the Auth browser-history guard use same-origin
external ES modules served by Propshaft. Auth views and their partials contain no inline scripts or
inline event handlers. Passkey responses allow the same-origin WebAuthn module; pages that invoke
the history guard allow its same-origin module and only provider sources already required by that
page, such as Cloudflare Turnstile. Auth pages that use neither module remain script-free.

Passkey ceremonies still start only on explicit user action and deliver credential results through
normal Rails form submissions. They do not use scripted redirects, location changes or automatic
submission. The Visa browser-history response remains owned by its existing surface path and is
outside this Auth amendment.
