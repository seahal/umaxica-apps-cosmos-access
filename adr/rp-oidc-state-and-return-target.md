# RP OIDC `state` as a Signed JWS and the Return Target

## Status

The owner approved the 2026-11-18 Base FAPI amendment below.

**Accepted (2026-10-23); RP Rails slice implemented 2026-10-24 (WU-39); amended 2026-11-13:** Access
signs and verifies this state as PS256 using RSA keys of at least 3072 bits, with no ES384
compatibility period. The remaining state and browser-binding requirements are unchanged. Owner
decisions D-149, D-150, D-151, D-152, D-153, D-154, D-155, D-160, D-162 of the 2026-10
authentication cycle; implementation in its work unit WU-43. The current implementation covers the
RP-owned signed state, path-only target, one-pending entry rule, callback interruption, and related
Rails tests. Production key rotation, external Jump/Edge behavior, and deployment evidence remain
separate operational work.

## Decision

1. **`state` is a PS256 JWS** signed with the RP's existing `oidc_client:<namespace>` key (no new
   key; sharing the key with client assertions is an accepted trade-off). Header `typ`
   `umaxica-oidc-state+jwt`; `alg` exactly PS256 in the header and the verifier allow list; `kid`
   resolved only in the RP's own key set. Claims at least `iss`, `aud` (state-specific), `jti`,
   `iat`, `exp`, `v`, and `target_link_uri`; never `sid`, `code_verifier` or session secrets.
   Verification uses the `jwt` gem's supported options (`verify_expiration`, `verify_not_before`,
   `verify_iat: { leeway: 30 }`; see [JWT validation](jwt-validation-and-key-risk-decisions.md)).
2. **Lifetime:** `exp = iat + 30 minutes` on the Rails clock that mints it; no grace; leeway only
   for a future `iat`. The OP curfew is a separate deadline on the database clock; the RP deadline
   ending a few seconds earlier is intended (D-160).
3. **Browser binding:** the RP cookie session holds one pending entry keyed by `jti` with
   `code_verifier` and `nonce`. `POST /sign` replaces any existing entry: one sign-in per browser
   and RP, the last start wins, and an earlier tab is refused at the callback — intended behavior.
   No per-`state` revocation (accepted); PKCE, single-use codes and `nonce` stay. Rails CSRF is
   unchanged and never replaced by `state`.
4. **Return target:** the RP's own `pt` is abolished. A protected page redirects to
   `GET /sign?target_link_uri=<path>`; `/sign` keeps it as a hidden field; `POST /sign` validates it
   again — a relative path on the RP's host, no query, no fragment, no dot segments or double
   encoding, not under `/sign` or `/oidc` — and puts it in `state`. An invalid value is ignored and
   the RP default page is used. After callback validation, code exchange and RP session
   establishment the RP redirects to it once. The path is signed, not encrypted: it is readable to
   the OP, Visa and Jump (accepted; concern recorded in
   `docs/backlog/2026-10-23-rp-target-link-uri-path-exposure.md`). Auth's own signed `pt` lane is a
   different mechanism and is unchanged.
5. **Cancel and abnormal endings:** the OP returns `error=access_denied` with the unchanged `state`
   and `iss`; the OP never reads `state` claims. The RP verifies `state`, consumes the pending
   entry, discards the target and redirects to `GET /sign/interruption`. The same page receives
   every other OP error except `login_required`, an invalid, expired or unknown `state`, a missing
   pending entry, a failed code exchange and a failed ID Token or `nonce` check. The page is one
   generic page (customer-visible copy, ja "ログインできませんでした。再度ログインしてください。",
   en "Sign-in could not be completed. Please sign in again."), shows no reason, never redirects on
   its own, writes nothing and is `no-store`; the reason is a server-side reason code only.
6. **Key rotation:** after rotating an RP key, the old public key stays verifiable for at least 30
   minutes plus the clock-skew leeway.

## Supersession

- [Redirect target lanes](redirect-target-lanes-pt-nt-xt.md) and
  [signed return targets](signed-return-targets-only.md): the RP lane's `pt` is replaced by
  `target_link_uri`; Auth's `pt`, `nt` and `xt` lanes are unchanged.

## Accepted amendment (2026-11-18)

This amendment governs the phased first-party FAPI scope described below.

For all first-party Visa RPs as they migrate, beginning with Base, amend decisions 1–6. Generate
state from 32 random bytes as 43 unpadded base64url characters. Governance PostgreSQL stores its
digest, a browser-cookie digest, the validated relative return path, expected issuer, nonce, PKCE
verifier and a strict 30-minute deadline. Preserve the target-path validation rules. The host-only
cookie carries an opaque handle. An active attempt retains the slot when another tab starts.
Atomically claim a matching, unexpired attempt once before exchange. On error discard the target and
follow the interruption policy. Only a successful session commit permits following the stored
target. Migrate start and callback together. Prior pending attempts restart. State signature key
overlap no longer applies to this opaque value.

Withdrawn 2026-11-18: form proofs, callback-specific cookies, cross-slot ordering, signed GET
handles and separate slot storage/cleanup.

### Base sign-up and sign-in slot

GET /sign only renders the ordinary Rails form with its session-bound CSRF token. It performs no
slot allocation or signing. On POST /sign apply rate limits, then same-origin Rails CSRF validation
before any admission work. With browser cookies disabled the Rails session needed to verify the
submitted form token is missing: refuse locally, show “Cookie を有効にして、もう一度開いてください”
(Japanese recovery copy), and make no attempt or PAR request. A missing slot cookie on a valid first
POST is normal. Resolve the Base RP session on its authority next. A live session returns a no-store
303 to rp_default_landing_path with no new handle, attempt or PAR; an expired or revoked session
credential alone does not take this branch. Fail closed on unavailable authority.

For a new admission, reuse a single well-formed __Host-rp_login_slot cookie or, only if absent,
generate 32 CSPRNG bytes. Encode as 43 unpadded base64url characters. Reject duplicate, malformed or
noncanonical values; take the value only from this host's cookie. Keep this unsigned marker in its
own cookie, independent of Rails CookieStore. It cannot authorize login or stand in for CSRF, state
or user authentication. Store SHA-256 of the decoded bytes. Commit the pending attempt before
calling PAR, without holding DB locks during HTTP. Only after PAR succeeds for the still-live
attempt, return the Visa 303 with Set-Cookie for that same handle (Secure, HttpOnly, SameSite=Lax,
Path=/, no Domain, Max-Age=3600). Set this age also when reusing the handle: one hour covers the
full 30-minute attempt even if the previous cookie was near expiry. The DB attempt deadline still
controls acceptance.

**S-1.** After PAR returns, check the original ID, status and DB deadline under the admission lock.
A PAR failure, timeout, or success for an attempt already cancelled, replaced or expired returns a
no-store 303 to the fixed same-origin /sign/interruption. Emit no Set-Cookie, including Rails
session refresh, flash or deletion, on the redirect or its landing. On PAR failure mark only that
start's own still-live pending row failed. Never alter its successor. If cancellation commits after
a successful recheck, an already-sent Visa redirect may arrive late; the callback must still reject
the cancelled ID. After a crash the original deadline releases the attempt.

At /oidc/callback require the expected issuer, one opaque state, exactly one code or error and one
canonical handle cookie. Look up the attempt by state digest in this realm/client; compare the
SHA-256 digest of the echoed handle with its stored handle_digest in constant time and require a
live DB deadline. Reject missing, duplicate or mismatched parameters and competing callbacks with an
unrelated live session before any exchange or session write. A validated error can terminate only
its own pending attempt.

**S-2.** For a valid code response to a pending attempt, read clock_timestamp() after acquiring the
handle and attempt locks. Require expires_at minus that time to be at least the enforced total
token-exchange timeout plus a positive final-commit allowance. Use the same timeout as the HTTP
client, including connection, response and any permitted DPoP nonce retry in one elapsed-time
budget. A smaller remainder returns the interruption redirect before token HTTP; conditionally close
only that pending attempt as failed (expired if already at its deadline). Otherwise claim the exact
ID as exchanging, release locks and start the exchange. At finalization recheck the original
deadline under all final-commit locks, immediately before the session write. At or past expiry,
discard the result and write no session or session cookie. The allowance never extends the deadline
or guarantees success after a lock wait.

**S-3.** Handle a repeat validly bound code callback as a read-only request. Require the same
realm/client, issuer, state, handle and unexpired attempt before revealing its status. If already
exchanging, return a no-store 303 to the fixed same-origin /sign/processing page showing
“ログイン処理中です” (Japanese status copy). If completed, return a no-store 303 to
rp_default_landing_path only when the browser presents the still-live RP session created by that
exact attempt. Verify its immutable attempt-to-session association recorded at the successful
commit. A matching subject alone is insufficient. If the session cookie is absent, expired, revoked
or belongs to another attempt, use /sign/interruption. All these duplicate branches perform zero
exchanges, create no session and send no Set-Cookie, including middleware writes. Neither the status
nor interruption page receives code, state or an account identifier.

**Accepted limit (2026-11-18).** Two tabs can pass CSRF and POST before either has received a slot
cookie. Each can start under a different handle. If a callback carries the other handle it is
refused. If both callbacks carry their respective handles before either sees a live session, both
accounts may succeed and cookie delivery order may determine the active account. The owner accepts
this boundary, including loss or partitioning of cookies. First admission wins per handle and RP.

### Abandoned Base login (F-1)

**S-4.** A competing ordinary POST returns a no-store 303 to the same-origin GET /sign, with no
Set-Cookie or flash. The GET reads the live attempt for the echoed handle and RP using DB time. When
one exists, render “このログインを中止してやり直す” (Japanese button label) with Rails CSRF and that
exact immutable attempt ID in the form body. Otherwise show the ordinary start. Rendering does not
change the attempt or its deadline. The submitted ID is a selector; the server verifies ownership
and status again under lock. Closing a tab, going Back or submitting an ordinary start preserves it
until its 30-minute deadline. The explicit same-origin POST requires CSRF, the existing handle and
the expected attempt ID bound to the restart form. Under the admission lock, lock that row and
verify the RP, digest, ID, active status and deadline. Cancel it and insert its successor with a new
ID, state, nonce and PKCE verifier in one transaction. Rollback leaves the prior attempt intact. Run
PAR after commit. A stale or repeated restart for an expired, replaced or otherwise inactive ID
returns a no-store 303 to /sign without creating a new attempt, invoking PAR or setting a cookie. A
separate user submission is required to start again. The ordinary live-session landing rule and
authenticated GET rule remain in force. If the old session commit won, keep it; if cancellation won,
the old callback or exchange worker cannot commit. Without the matching handle refuse cancellation
and explain that the old attempt can remain pending until expiry.

### Base callback, logout and final commit

At token return, acquire the sid lock, then the handle admission lock, then lock the original
attempt by its immutable ID and the active binding/session. Require the same RP and handle digest,
exchanging status, unexpired DB deadline, valid sender-key generation and no sid tombstone. Commit
the session with its originating attempt ID, the OP binding and that attempt's transition to
completed atomically. A missing, expired or replaced row cannot authorize a write. Only the
successful commit sets the session cookie. Cleanup and late error handling affect only the named
attempt ID.

A verified logout arriving first records a durable tombstone even when the session does not exist.
If logout arrives second it revokes the newly committed session. Preserve the existing bounded
propagation contract until logout is received. ID-token expiry is independent of local session
expiry and logout enforcement.

### RP database layout and losing exchanges (N-3/N-5)

In Governance rp_base_app and rp_base_org, use rp_login_attempts as the sole admission record. Use
the same schema when another registered RP migrates. All columns are NOT NULL: id (UUID primary key
generated by the server, never reused), handle_digest and state_digest (bytea, each exactly 32
bytes; state_digest UNIQUE), client_id, issuer, nonce, verifier, sender_key_version, return_path and
status (text), expires_at (timestamptz). Protect the verifier as a secret. Constrain status to
pending, exchanging, completed, cancelled, expired or failed. Index expires_at for attempt
retention. Enforce one live attempt in PostgreSQL:

```sql
CREATE UNIQUE INDEX ON rp_login_attempts (handle_digest, client_id)
  WHERE status IN ('pending', 'exchanging');
```

The immutable attempt ID identifies the exact admission during cancellation and finalization. Its
status and deadline fence stale workers. The index also covers the interval during token exchange.
Serialize admission even when no row exists using a transaction-scoped advisory lock derived from
the realm, client_id and full handle digest. Under this lock, read the database clock after waiting.
Move an expired pending/exchanging row to expired before checking for a live row. If a live attempt
remains, refuse the later start locally before PAR and offer the explicit cancel-and-restart action.
Leave the winner and its deadline intact and send no Set-Cookie. Otherwise insert the new pending
row. Use full column equality for decisions. A lock hash collision only serializes unrelated starts.
Treat a uniqueness conflict as a refused start; never replace the winner. Terminal rows can follow
normal retention. Late callbacks and workers cannot recreate an attempt.

Use a separate rp_op_session_tombstones table (issuer, realm, client_id, sid text composite PK,
revoked_at timestamptz). Keep active rp_op_session_bindings for real linked identities only; migrate
legacy revoked rows into tombstones before requiring identity_binding_id on active rows, and remove
revoked_at from the active-only representation. Never infer revocation from NULL. Retain tombstones
through every possible late callback; never reuse a retired sid. Serialize by transaction advisory
lock on the canonical issuer/realm/client/sid tuple (including absent bindings), then the handle
admission lock(s), then attempt row(s), then active binding/session whenever applicable. For
multiple advisory keys in a namespace, deduplicate and take them in stable key order. Admission
needs only the handle lock and attempt. Logout takes the sid lock before any affected handles; a
callback with a previously unseen sid still consults its tombstone. Token HTTP runs outside these
locks. Logout-first leaves a tombstone and no active session. While A is pending or exchanging, a
later B start for the same slot leaves A untouched and creates no B attempt.

For this login-only exchange issue no refresh credential. Cap the actual Visa grant's usable
lifetime at the returned access token expiry (at most five minutes and never past root expiry). On
final rejection destroy the losing attempt's token values; the grant naturally becomes unusable by
its deadline even if Base crashes. A grant is not an RP session or a device-limit slot. A reused SSO
root remains valid; a newly created root consumes its own slot until root expiry or revocation. At
capacity apply the
[waiting-slot decision](root-login-establishment-boundary.md#waiting-slot-amendment-2026-10-16).
Open one actor-owned resolution without issuing a root or RP credential. The user may cancel or
select a full-access session for removal. Recheck capacity under the actor lock before promotion. A
further sign-in while that resolution is open is refused. Verify promotion, cancellation and racing
admissions without automatic eviction. Test immediately after the race and after grant expiry: zero
losing RP sessions/cookies, no usable losing grant after deadline and no other session evicted. This
disposal policy is scoped to login-only grants.
