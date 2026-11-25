# Visa stores validated pushed authorization requests in PostgreSQL

## Status

Accepted by the owner on 2026-11-18 for the Base FAPI design. Amended by the owner on 2026-11-25
for the FAPI 2.0 optional PAR attributes described below.

## Decision

Visa stores validated PAR parameters for a maximum logical lifetime of 60 seconds. Return an opaque
request URI containing 32 CSPRNG bytes encoded as unpadded base64url. Commit a unique SHA-256 digest
and client/issuer/realm-bound parameters before returning the URI. The random value itself travels
only in the PAR response and the subsequent authorization request.

Consume the row under lock on the first eligible authorization GET. Check expiry on the database
clock after acquiring the lock. Bind the browser, create one transaction and preserve the original
next Location atomically. Move required fields to the transaction and discard the pending payload.
Until the original expiry, a repeat from that browser receives the stored retry Location. Refuse another
browser without changing state. Never renew an Auth reference. An expired handoff requires a new
login. Refuse at the deadline even if expired-row cleanup has not yet run. Purge expired rows
independently of ongoing transactions. Failure of PostgreSQL fails the operation closed.

## Consequences

The authorization URL length is independent of the validated parameters. Availability now depends on
a database write at PAR admission. Keep payloads and references out of logs. The PAR-specific JWE
key and associated issuance monitoring are withdrawn. PS256 signing and DPoP bindings retain their
existing policies. See
[RFC 9126 section 2.2](https://www.rfc-editor.org/rfc/rfc9126.html#section-2.2).

### Realm-local PAR schema

| Database    | New tables                                                                            | Changed table                            | Existing PKCE table reused                  |
| ----------- | ------------------------------------------------------------------------------------- | ---------------------------------------- | ------------------------------------------- |
| op_base_app | client_oidc_pushed_requests, client_oidc_par_receipts, client_oidc_par_contexts       | client_oidc_authorization_transactions   | client_oidc_authorization_pkce_challenges   |
| op_base_org | operator_oidc_pushed_requests, operator_oidc_par_receipts, operator_oidc_par_contexts | operator_oidc_authorization_transactions | operator_oidc_authorization_pkce_challenges |

Select option (a), dedicated short-lived PAR rows copied on consumption. Option (b) would insert a
pushed status in each transaction status reference table and extend the status-facts CHECK. Both
transaction schemas already require login_challenge and login_challenge_expires_at before insert,
while browser_session_ref must be NULL in initial status 10. Option (b) would change admission
invariants for existing writers or manufacture challenge data before the browser arrives. Option (a)
preserves those constraints and isolates PAR cleanup from established transactions.

The following column contract applies independently in both databases. All new columns are NOT NULL.
All primary keys and unique constraints create unique B-tree indexes. The only additional indexes
are the expiry indexes specified below. Database row type distinguishes unclaimed PAR from a retry
receipt. Existing nullable transaction fields acquire no new state meanings.

- **pushed_requests**: reference_digest bytea PRIMARY KEY, CHECK octet_length = 32 (SHA-256); issuer
  text, realm text, client_id text, redirect_uri text, scope text, state text, nonce text, dpop_jkt
  varchar(43), code_challenge varchar(43), code_challenge_method text, prompt text, max_age integer,
  created_at and expires_at timestamptz(6). CHECK issuer and redirect_uri begin with https://, realm
  equals 'app' or 'org' respectively, client_id is nonempty, scope contains the discrete openid
  token, code_challenge matches ^[A-Za-z0-9_-]{43}$, method = 'S256', expires_at = created_at +
  interval '60 seconds'. `state`, `nonce`, and `dpop_jkt` remain NOT NULL; an omitted value is stored
  as `''`. A nonempty `dpop_jkt` must match ^[A-Za-z0-9_-]{43}$. Explicitly supplied `state` and
  `nonce` must be nonempty; omitted values are valid. Response type is fixed to code at admission.
  Validate the exact configured issuer, client registration, callback and scope in the service.
  CHECK prompt IN ('omitted','none','login','create') for App, exclude 'create' for Org. CHECK
  max_age >= -1. Internal 'omitted' and -1 represent absent parameters; reject those literal wire
  inputs. Zero remains a request for fresh authentication. Index (expires_at).
- **par_contexts**: transaction_id bigint PRIMARY KEY REFERENCES the realm transaction's id ON
  DELETE CASCADE, issuer text, realm text, dpop_jkt varchar(43), prompt text, max_age integer,
  browser_digest bytea. `dpop_jkt` remains NOT NULL and is either `''` or a 43-character
  base64url thumbprint. Apply the issuer/realm/prompt/max_age checks and CHECK
  octet_length(browser_digest) = 32. This row holds the durable first-browser binding and profile
  parameters through the ceremony. Use the SHA-256 digest of the server-generated high-entropy
  host-only Visa browser handle. Do not repurpose the legacy nullable browser_session_ref,
  oidc_prompt or oidc_max_age to track PAR state.
- **par_receipts**: reference_digest bytea PRIMARY KEY with the same digest-length CHECK,
  transaction_id bigint UNIQUE REFERENCES par_contexts(transaction_id) ON DELETE CASCADE,
  original_location text CHECK it begins with https://, expires_at timestamptz(6). The service
  writes the exact validated redirect and copies the original expiry. Index (expires_at). Lookup
  joins the context for client/issuer/realm and browser verification (client_id lives on the linked
  transaction). Restrict access to Location as sensitive authorization data.

The first successful silent authorization redirect carries the authorization code. Its receipt stores
the registered callback with `error=invalid_request_uri`, the original state, and issuer. A bound
browser retry returns that callback without issuing or redisclosing a code. Interactive and Step-Up
retries return the original handoff Location. A foreign browser cannot read any receipt Location.
Exclude receipt values from statement and bind logging, ORM inspection, APM, support exports, and
analytics. Legacy receipts expire on their original schedule. A successful legacy silent receipt is
converted to the same error response at the bound retry boundary.

For FAPI 2.0 PAR, `dpop_jkt` is optional. If the request supplies both `dpop_jkt` and a DPoP proof,
their thumbprints must match. A valid DPoP proof without `dpop_jkt` supplies the persisted thumbprint;
an explicit thumbprint without a proof remains pinned for token redemption. If neither is present,
the PAR rows store `dpop_jkt = ''`; code redemption still requires a valid DPoP proof and binds the
issued access token to that proof's key. The `state` and `nonce` fields also use `''` for omitted
values. Callback redirects omit blank `state`, and ID Tokens omit blank `nonce`.

The CHECK-constraint rollback restores the original nonempty requirements only when no pushed
request, PAR context, or authorization transaction contains an empty sentinel. It refuses while such
rows remain; it does not rewrite persisted authorization data.

- At first eligible GET, lock and check the pending row with clock_timestamp() after lock
  acquisition. In one transaction create the existing authorization transaction (including
  client_id, redirect_uri, response_type=code, scope, state and nonce), insert its existing PKCE
  child using the transaction FK and S256 values, create context and receipt, then delete the
  pending row. On a concurrent miss read the committed receipt with a fresh snapshot and recheck
  expiry and binding. Never renew Location. Keep digests unique across both short-lived sets by
  serializing issuance/claim for each digest and regenerating on collision. A database, lock or
  commit failure returns no usable handle, redirect or authentication success. An ambiguous commit
  is recoverable only through committed records and the same browser.
- Visa runs a cleanup job in each database every minute. Select expired pending rows and receipts
  via their expiry indexes in bounded batches with row locks and SKIP LOCKED. Retry failed batches
  and alert on lag. Every read refuses at expiry independently of physical cleanup. Context and PKCE
  follow transaction retention, not the PAR expiry job.

**Pre-deployment cutover per realm.** The owner permits an incompatible cutover. Fence legacy
writers and disable unmigrated clients. In op_base_app invalidate and clear incompatible
pre-deployment authorization state before installing and validating the replacement code-only CHECK,
chk_client_oidc_txns_response_type. Preserve linked audit evidence. Install the new client tables
and enable Base App only after its checks pass. Run the same sequence independently in op_base_org
with the operator tables and chk_operator_oidc_txns_response_type. Verify that no legacy writer can
insert or update incompatible rows before validating either constraint.

Discard all outstanding pre-cutover authorization codes and their redemption authority, including
transport aliases. Verify an old code cannot be exchanged even with its original client and
verifier.

On a failed rollout leave the affected registrations disabled, invalidate partial attempts and
correct the schema or software before re-enabling FAPI. Recover by fixing the FAPI implementation
while admission is stopped; restoring the legacy implementation or accepting old codes is excluded.
Re-enablement always requires the mandatory profile.

### Admission limits and concurrency

Before decoding or verifying signatures, cap the PAR body at 32 KiB, form fields at 24, each JWT or
encoded JWK at 8 KiB, nonce at 512 bytes and proof/assertion jti at 256 bytes. Apply limits also
to streamed bodies and decoded fields. These are proposed deployment defaults to validate against
the largest registered PS256 requests. Reject oversized bodies with 413, invalid field sizes with
400 and exhausted per-client admission quota with 429. Initially cap unconsumed PAR at 1,000 per
registered client; measure concurrency and adjustment needs before rollout.

Under the per-client quota lock, count pending rows for this realm/client with expires_at strictly
greater than clock_timestamp() after lock acquisition. Exclude receipts and expired rows awaiting
cleanup. Accept one request at 999 live rows, reject at 1,000, and accept again when one expires
even if cleanup is paused. Test concurrent starts at 999.

Within the realm transaction, all issuers take a per-client quota lock before checking capacity. All
issuance, claim and receipt writers take the same transaction advisory lock derived from the
reference digest before inspecting either digest table or taking row locks. Use distinct lock
namespaces, one digest per transaction, and compare the full digest. A lock-key collision merely
serializes operations. Retry a generated digest collision in a fresh issuance transaction. Force a
digest collision in tests. After waits read clock_timestamp(), refuse at expiry, and report only
remaining whole seconds after commit. Do not round up or extend a deadline.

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

Bootstrap storage, atomicity and terminal error routing are specified in
[the continuation ADR](sign-in-path-continuation-protocol.md#bootstrap-storage-and-terminal-response-n-2n-4).

For prompt=none bootstrap completion, check PAR expiry first under lock using current DB time. If
expired, return a local generic 400 and issue no redirect from the expired record. If PAR and the
registered destination remain valid but the previously reusable session expired or was revoked
during bootstrap, return login_required with the original state and iss. Neither outcome creates
root or grant authority or issues a code. Exercise both deadlines independently and both expiring
together, including during a lock wait.
