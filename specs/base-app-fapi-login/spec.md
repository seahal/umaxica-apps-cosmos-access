# Base App login through Visa and Auth

Status: the owner requires Visa PostgreSQL storage for PAR. The design was reviewed by Claude; the
owner approved the scoped Base FAPI ADR amendments. Runtime implementation and conformance
verification remain open. Date: 2026-11-18. Baseline: Access
616cb0ef08d4d070d253239e040231ab48d81984. The owner selected Base App as the initial RP. Another
Codex implements; Claude reviews. This document is an implementation and security-review handoff,
not a claim of working login or standards certification. Repository prose is English; the
user-facing handoff is Japanese.

## Outcome and scope

Complete one real browser journey from Base App through Visa App and Auth App to a working Base App
session. Use OIDC Authorization Code Flow with PKCE S256 under the FAPI 2.0 Security Profile. The RP
is a confidential server-side client. OAuth 2.1 alignment is pinned to draft-ietf-oauth-v2-1-17, not
a final RFC. OIDC means OpenID Connect Core 1.0 incorporating errata set 2. FAPI means the final
FAPI 2.0 Security Profile, not an automatic claim of Message Signing compliance.

The first implementation covers base-app-ww in cosmos-governance and Visa/Auth App in cosmos-access.
This cutover covers ordinary sign-up and sign-in only. Both use the existing registered login
redirect URI and CANONICAL_RP_CALLBACK_PATH (/oidc/callback). At migration disable Base App and Org
step-up initiation, its /verification/oidc/callback receiver and its separate usable redirect
registration. Fence outstanding step-up requests and returns. Protected operations requiring fresh
verification stay unavailable. Neither ordinary login nor a legacy flow can satisfy that
requirement. The owner accepts this period of unavailability (2026-11-18). Migrating and reopening
step-up on FAPI for both Base App and Org is mandatory follow-up. The overall migration is
incomplete until both are operating and AC-9 is verified. See the
[step-up migration backlog](../../docs/backlog/2026-11-18-base-step-up-fapi-migration.md).

Migration is mandatory for the remaining RP registrations, including Core, Palm, Edit, Warp and Org.
The present assignment delivers design, inventory, verification criteria and review instructions. It
does not activate endpoints, migrate retained data, create accounts, or establish runtime
acceptance.

## Mandatory FAPI acceptance (owner decision, 2026-11-18)

FAPI 2.0 Security Profile Final conformance is a mandatory acceptance condition. The latest owner
decision supersedes the earlier browser-only/no-backchannel preference and blanket 307 requirement
wherever they conflict with this condition.

The user completes the journey in the browser. Base acts as a confidential server-side RP and
performs authenticated PAR and authorization-code exchange with Visa. Base retains the PKCE verifier
and private keys server-side. Use private_key_jwt and DPoP with PS256 under the selected profile;
browser redirects do not carry DPoP proofs.

The current Base login uses a locally committed RP session. No use of a Visa-issued access token for
a post-login UserInfo/API call was found in the inspected Base path. Existing authority API clients
use separately issued authority tokens. The FAPI code/token protocol remains required even when Base
does not subsequently call UserInfo. Define the issued access token's minimal scope and resource
audience and its server-side retention/disposal policy; do not invent an API call just to consume
it. Functional login and full profile conformance require separate evidence.

Every applicable mandatory FAPI requirement must be implemented and verified. Map the full profile
to implementation and tests, document dispositions for recommendations, and leave failed or
unverified mandatory checks open as release blockers. Do not waive failures as expected merely to
declare completion. Record conformance-suite version, configuration and complete results; passing
selected Rails tests alone does not establish conformance or certification.

The Base FAPI client profile remains PS256-only and explicitly requests PS256. Visa's local OP
implementation can additionally sign ID and Back-Channel Logout Tokens with RS256 for external OIDC
clients when a realm-specific RS256 key is configured; this does not authorize RS256 for FAPI
clients. The live App endpoint observed on 2026-11-24 was still PS256-only, and no RS256 key or
deployment change is included here. Full OIDC OP conformance and certification remain unverified.
Browser-binding behavior still requires runtime verification.

## Observed baseline and missing capabilities

| Area              | Evidence                                                                                                                                                       | Consequence                                                                   |
| ----------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------- |
| Base request      | Governance app/controllers/concerns/oidc_sso_initiator.rb requests id_token                                                                                    | Start and callback both need code-flow migration                              |
| Base registration | Access app/values/oidc_client_stores_static_client_store.rb registers Base id_token                                                                            | Change the client contract together with Governance                           |
| Visa start        | app/controllers/concerns/oidc_authorization_start.rb rejects non-code types                                                                                    | An error returning to Base is not successful authentication                   |
| Auth              | config/routes/auth.rb maps sentry and credential routes to unavailable_ceremonies                                                                              | Restore a real credential ceremony and its admission boundary                 |
| Visa completion   | config/routes/visa.rb maps result/cancellation routes to unavailable_ceremonies                                                                                | Implement the Design D result continuation GET                                |
| Token exchange    | app/services/oidc_token_exchange_coordinator.rb returns temporarily_unavailable for authorization_code and does not retain constructor code/verifier arguments | Code issuance alone cannot complete login                                     |
| PAR               | No PAR route found in config/routes/visa.rb                                                                                                                    | Implement authenticated RFC 9126 admission and request_uri lifecycle          |
| Client assertions | app/values/oidc_client_assertion_jwt.rb uses token endpoint audience                                                                                           | FAPI issuer audience contract needs coordinated RP/AS migration               |
| Sender constraint | Existing DPoP modules; token coordinator allows Bearer without binding                                                                                         | Require and enforce DPoP for this profile across token and resource endpoints |
| Refresh           | Token coordinator routinely rotates refresh credentials                                                                                                        | Reconcile with FAPI 2.0 refresh rules before enabling refresh                 |
| Discovery         | response_types_supported is code, but auth methods include none/client_secret_post                                                                             | Metadata and enforcement must accurately describe the chosen profile          |

Existing code, models and service tests are reuse candidates, not evidence that the public path
works. In particular, historical sequence diagrams saying Base receives 503 are stale after baseline
commit. The earlier claim that code-profile clients only needed Auth/result routes omitted the
disabled token exchange. Treat all three missing boundaries as release blockers.

## Target sequence

```mermaid
sequenceDiagram
    participant B as Browser
    participant R as Base App (Governance)
    participant V as Visa App (Access)
    participant A as Auth App (Access)
    B->>R: GET /sign
    R-->>B: Rails form and session-bound CSRF token
    B->>R: POST login start with CSRF token and Rails session
    R->>R: Rate limit and validate CSRF; refuse live App session with 403
    R->>R: Reuse or generate handle; commit pending attempt with handle and state digests
    R->>V: POST PAR with private_key_jwt, code, S256, nonce, state, dpop_jkt
    V-->>R: request_uri and expires_in
    R-->>B: 303 to Visa with client_id and request_uri; set slot cookie
    B->>V: Authorization GET (Design D continuation)
    Note over B,A: On first contact without a cookie, use a non-consuming same-host 303 and verify the echoed cookie
    V->>V: Validate PAR/client/realm, bind Visa browser, consume request_uri, create transaction
    V-->>B: 303 to Auth with handoff reference (direct registered navigation)
    B->>A: Browser-bound admission GET under existing Design D exception
    B->>A: Same-origin protected POST and credential ceremony
    A->>A: Verify credential and register bound evidence
    A-->>B: 303 to Visa with opaque result reference
    B->>V: Result GET (Design D continuation)
    V->>V: Verify binding, commit root authority and one redeemable grant
    V-->>B: 303 to registered Base callback with code, state, iss
    B->>R: Callback
    R->>R: Validate state, handle digest, attempt status, issuer and expiry
    R->>V: POST token with code, verifier, assertion and DPoP proof
    V->>V: Atomically validate and redeem grant with sender binding
    V-->>R: ID token and sender-constrained access token
    R->>R: Validate ID token and commit RP session
    R-->>B: Host-only session cookie and clean product URL
```

Use the pre-split App screens at Access commit `308af3589` as the reference for layout, copy, and
user-facing steps. Prefer native HTML controls and validation where they meet the interaction
requirements. Use links and forms for navigation. When a POST redirects, the server sends a 303.
Scripted redirects, location changes, automatic submission, and eval are forbidden. Auth's passkey
page may use a minimal nonce-authorized script to call navigator.credentials on explicit user action
and place its result in the form the user submits.

Owner clarification (2026-11-19): Auth App's email sign-up entry and OTP page may load Cloudflare
Turnstile for code issuance, resend, and verification. Auth requires a successful server-side
challenge before those operations, including when JavaScript is disabled or the verifier is
unavailable. Other login pages send script-src 'none'.

Before any consumption on Visa authorization GET, Auth admission GET and Visa result GET, reject
speculative requests with Sec-Purpose indicating prefetch or prerender, including combined tokens.
Keep the existing navigation checks. Record Sec-Fetch-User on real Chromium, Firefox and Safari
redirect chains from both user POSTs, including intermediate continuations and retries. Decide
whether to require '?1' after those results; its absence alone is not a rejection today.

The Base login form submits an ordinary start or an explicit cancel-and-restart. This POST and the
Auth credential POST both require CSRF protection. System hops are Design D continuation GETs that
may consume one record atomically: the Visa authorization GET (consumes the request_uri and creates
the authorization transaction), the Auth admission GET (existing), and the Visa result GET (commits
root authority and issues the code). Every one of them satisfies all six Design D conditions:
`Sec-Fetch-Mode: navigate` and `Sec-Fetch-Dest: document` required and HEAD refused; browser binding
checked before the record is touched; atomic consumption; same-browser retries follow the
endpoint-specific rules below and any other browser is refused without consuming; `no-store` and
`no-referrer`; clean final URL. Every other GET consumes nothing. Adding the Visa authorization GET
to the set of continuation endpoints is a scoped amendment to Design D (see "Direct login
transport").

After a state-changing browser POST in this login flow, use HTTP 303 See Other to a GET continuation
or callback (owner decision, 2026-11-18). This implements the FAPI 2.0 Security Profile section
5.3.2.2 recommendation and replaces the earlier blanket 307 owner decision.

A request containing user credentials MUST NOT be redirected with HTTP 307. Verify that passwords,
OTP values, passkey assertions and source-origin CSRF tokens are not forwarded to Visa, Auth or Base
as a replayed POST body. Test the real browser's next method, destination and body, as well as exact
callback parameters, cookie delivery and Origin behavior. The FAPI prohibition is conditional on
credentials; 307 alone is not a universal conformance failure.

The selected Base FAPI login path uses direct HTTPS navigation between Base, Visa and Auth,
including errors, cancellation and completion. Jump is excluded from this entire login path.
Preserve the registered callback URI and protocol parameters without an rt wrapper. This requires
the scoped ADR amendment below; it does not change other product navigation or other RP profiles. A
callback never depends on fragments being visible to Rails.

## Ownership and durable bindings

Auth owns credential challenge and proof. Visa owns authorization requests, root authority, code
grants, issuer keys and authority tokens. Base owns login initiation, callback state, RP cookies and
product authorization. Governance actor authority and Access token authority must retain their
existing explicit interfaces; inspect cross-database effects before any transaction rewrite.

Base binds its pending state, nonce and verifier to its browser at initiation. Backchannel PAR does
not prove possession of a Visa browser cookie. Visa establishes its own browser binding on the
authorization continuation GET before creating Auth handoff state. Bind each PAR/request transaction
to client, realm, exact redirect URI, scope, PKCE challenge, nonce, state, expiry and DPoP key
thumbprint. Bind Auth admission and result to the originating Visa transaction, initiating browser,
principal, ceremony generation and required authentication context. Do not accept a principal
identifier supplied by the browser as authenticated evidence.

Use existing opaque references and digest storage. PostgreSQL is the durable authority; Valkey
transport expiry cannot undo a committed finalization or make a redeemed grant reusable.
Finalization, grant redemption and session issuance require atomic conditional writes/row locks.
Cookies and successful audit events follow commit. Keep root session and RP session ownership
separate even when legacy names use Base for root authority.

Authorization codes expire within 60 seconds. Select narrower configured limits if operationally
appropriate and test exact boundaries.

### PAR request_uri

Visa issues a fresh 32-byte cryptographically random reference encoded as 43 unpadded base64url
characters. The wire value is `urn:ietf:params:oauth:request_uri:<reference>`. Visa stores the
validated PAR in PostgreSQL under the SHA-256 digest of the reference and returns HTTP 201 with the
positive whole seconds remaining until the stored deadline after commit (at most 60); refuse an
exhausted handle. See [PAR storage](../../adr/visa-par-postgresql-storage.md).

- **Same-browser reuse within the lifetime is allowed.** Reload, back navigation or a repeated
  authorization GET from the bound browser returns the original Location while now < exp. This
  exception to Design D condition 4 applies only to this GET. Never reissue the Auth reference or
  extend its deadline. At or after handoff issuance + 10 seconds, an unaccepted reference is refused
  and the user restarts at Base. After successful admission the credential ceremony follows its own
  deadline. At PAR exp refuse the authorization GET. A foreign browser cannot advance or consume the
  existing transaction.
- **Binding.** Visa checks the stored issuer, realm and client against the incoming request. Base
  sends only client_id and request_uri. Ignore unrecognized parameter names. Reject duplicate names
  and recognized prohibited overrides, including rt and PAR-only fields. Refuse malformed,
  duplicate, unknown or expired references before any transition.
- **Request leakage risk.** PKCE and DPoP prevent an unauthenticated third party from exchanging a
  code directly. They do not prevent Base from exchanging an attacker-authenticated code when that
  callback is injected into the initiating browser. FAPI sections 6.4 and 6.5 describe this residual
  session-integrity risk. First-consumer wins is not proof of browser identity. Apply the
  browser-binding, one-exchange and leakage controls below and retain adversarial tests.
- Clients use each request_uri for one authorization attempt. Read-only browser reload is tolerated
  only within that same attempt; it cannot restart, extend or replace the transaction.
- The backlog decisions to keep one-time security state in PostgreSQL rather than Valkey
  (`docs/backlog/2026-11-10-access-postgres-first-state-storage.md`,
  `docs/backlog/2026-11-11-move-valkey-auth-state-to-postgresql.md`) are respected: no Valkey key
  holds request_uri state.

### Authorization code

PAR consumption stores response_type=code only. Generate the authorization code at finalization. For
interactive login the Visa result GET verifies the bound committed Auth evidence. For silent login
the Visa authorization GET rechecks the reusable root. In one transaction in op_base_app lock
client_oidc_authorization_transactions, create or revalidate client_tokens and
client_device_sessions, record the finalization generation, base_finalized_at and issuance deadline
on the transaction. Org uses operator_oidc_authorization_transactions, operator_tokens and
operator_device_sessions in op_base_org. At prompt=none reuse the still-active root. Recheck the
authenticated evidence generation under the parent lock.

### Authorization code ownership (N-1)

At finalization insert one child of the locked realm authorization transaction:
op_base_app.client_oidc_authorization_codes or op_base_org.operator_oidc_authorization_codes. All
fields are NOT NULL: transaction_id bigint PRIMARY KEY/FK to the realm transaction, code_digest
bytea UNIQUE CHECK (octet_length(code_digest)=32), issued_at and expires_at timestamptz with
issued_at < expires_at <= issued_at + 60 seconds. Generate 32 random bytes, index their SHA-256
digest and cap expiry by parent authority. The child exists only after finalization. Commit it
together with root/device authority and base_finalized_at before delivery. At exchange lock the
parent, recheck digest, clock_timestamp(), all grant bindings and authority, then conditionally
claim the existing authorization_grant_redeemed_at and insert the token grant in that transaction.
Rollback publishes no tokens. This parent transition is the sole redemption decision. Remove
AuthorizationCodeStore and its Lua transitions after removing their callers. This supersedes the
historical Valkey code transport for migrated routes. Auth handoff transport is a different purpose.
With a live parent, test exchange at 59s and refusal at 60s and prove an unavailable Valkey
authorization-code namespace does not affect redemption. Any same-browser retry receipt containing
the original callback Location is sensitive, short-lived delivery data.

A code is short-lived, single-use and bound to redirect URI, client, verifier and sender key.
Concurrent redemption yields one successful grant consumption. A timeout after successful redemption
must not silently redeem again; restart login or use an explicitly designed recovery policy that
cannot mint a second grant. After finalization a repeated result GET is refused. Recovery starts at
Base. Crash tests must cover before commit, after commit and before response.

## Concrete security design (2026-11-18 refinement)

These choices refine the design for implementation and review. They do not attest runtime readiness.
Local numeric limits below are profile choices unless explicitly attributed to a standard.

### DPoP trust boundaries

Use DPoP for sender constraint and private_key_jwt for confidential-client authentication. TLS
authenticates the server and protects transport. These controls have different verification owners.

| Exchange           | Sender and verifier                     | Required binding                                                                                                                                                      |
| ------------------ | --------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| PAR                | Base server -> Visa PAR endpoint        | PS256 client assertion authenticates Base; dpop_jkt binds the future code to Base's DPoP key                                                                          |
| Code exchange      | Base server -> Visa token endpoint      | PS256 client assertion, verifier and PS256 DPoP proof must match the stored client/challenge/jkt                                                                      |
| Refresh            | Base server -> Visa token endpoint      | Same client and sender key as the refresh grant; fresh DPoP proof                                                                                                     |
| Protected API      | Base server -> resource server, if used | Authorization: DPoP access_token plus fresh DPoP proof; verifier checks cnf.jkt, ath, audience, scope and authority; require token_type=DPoP with no Bearer downgrade |
| Browser navigation | Browser -> Base / Visa / Auth           | Host-only cookies, pending state, nonce, CSRF and handoff bindings; no DPoP header required                                                                           |
| ID token           | Visa -> Base verifier                   | PS256 issuer signature and OIDC claims; DPoP does not replace ID-token validation                                                                                     |

For the first Base slice, no post-login resource API is required. Issue the protocol's access token
with openid-only scope and Visa UserInfo resource audience; it grants no product API permissions.
Base discards unused access/refresh token values after verifying the response and committing its
local session. The initial login does not request offline access; client refresh capability is
retained for profiles that use refresh tokens. Token disposal is not token revocation. It must not
place them in browser storage or cookies. Client refresh support is tested separately as required by
the profile; the first login journey does not depend on using it. A deployed UserInfo/resource
endpoint must enforce the same DPoP binding even if Base does not call it. Evidence for
resource-server enforcement remains required before a corresponding claim.

Base uses Governance's existing repository-wide RSA-3072 PS256 signing key for both client
assertions and DPoP, consistent with the owner amendment in
`adr/cosmos-jwt-ps256-and-op-signing-in-aws-kms.md`. This replaces the earlier per-login sender-key
proposal; no per-client/per-login KMS keys are provisioned. Each attempt pins its public thumbprint
and KMS key version at initiation; key rotation never silently changes an existing grant's binding.
Different attempts still have independent state, nonce, verifier and proof jti. Visa stores the
public thumbprint, never the RP private key. A DPoP JWK is public and is checked against the grant;
it is not accepted as client registration or as a replacement for private_key_jwt.

Shared keys enlarge the compromise blast radius and correlate attempts. DPoP and client
authentication are not independent defenses against compromise of this shared signing authority. The
owner accepts this risk (2026-11-18): compromise of a repository signing key allows forgery
regardless of key separation, so the response is to stop the affected service (see "Key operations
and failure handling"), not to keep running on a separate key. This system is not life-critical,
public infrastructure or military, and non-stop operation under key compromise is not a goal. Each
verifier enforces its own typ, issuer/audience where applicable, endpoint, client and purpose
contract. DPoP uses RFC 9449 claims, not invented mandatory iss/aud claims. Base selects tokens by
the pinned issuer, client, resource and grant record; it never accepts browser-supplied access
tokens or sends a token to a resource outside that record. Review the stolen-token injection threat
in FAPI section 6.3 because a common sender key alone cannot distinguish issuers. Disposal of unused
tokens does not destroy this shared key or revoke the grant. Key loss/compromise requires revocation
and fresh authorization.

Base sends dpop_jkt in the PAR body. Visa must also support the RFC 9449 section 10.1 PAR
DPoP-header method; validate a supplied proof and require equality when both forms are present.
Base's normal path need not send a PAR DPoP header.

Every proof uses typ=dpop+jwt, PS256, a public RSA JWK, unpredictable jti, iat, htm and htu. Reject
private RSA parameters (d, p, q, dp, dq, qi, oth), unsupported critical headers and malformed keys.
Compute the RFC 7638 thumbprint from canonical public key members. Reject all other algorithms.
Validate htu as the externally configured endpoint URL without query/fragment under RFC 9449
normalization rules; proxy headers cannot select the canonical origin. Bind access-token API proofs
with ath. A public key inside a proof demonstrates possession, not registered client identity.

Accept proof iat between now-60 and now+30 seconds, inclusive. Atomically reject repeated (verifier
security domain, jkt, jti); retain replay records strictly past the final inclusive acceptance
instant on every verifier, including worst-case inter-node clock difference and cleanup precision.
Stop accepting if clock bounds cannot be established. Concurrent nonce challenges must not
invalidate independent live requests using the same key. All workers use shared replay state.
Storage failure refuses the request; stateless API validation cannot be used on this profile. Test
exact endpoints and method substitutions as well as time bounds.

Visa uses unpredictable 256-bit DPoP nonces, valid for 60 seconds, scoped to issuer, endpoint role
and sender key. AS and resource-server nonce domains remain separate. A nonce challenge is returned
before code/grant consumption. Base retries at most once per exchange with the new nonce, a new
proof jti/iat and a fresh client assertion; repeated challenge ends that attempt explicitly. An
unknown network outcome after possible redemption ends the login attempt rather than blindly
replaying a one-use grant. Resource requests use their protocol-specific nonce error response.

### PAR storage and atomic consumption

The pending row holds the unique reference digest, issuer, realm, authenticated client, exact
redirect URI, code response type, scope, state, nonce, PKCE S256 challenge, DPoP thumbprint,
optional prompt/max_age and a database expiry timestamp. Store validated values only. Exclude raw
references, assertions, proof JWTs, credential material and verifier. Return no-store/no-cache.

After navigation checks, lock the row and check the current database time after lock acquisition.
Require now < expiry and recheck client enablement, registered callback and allowed scope. First
consumption binds the browser and creates one authorization transaction with the original next
Location in the same commit. Copy only the fields needed by the continuing ceremony and clear the
pending payload. Retain the digest-to-transaction mapping for same-browser retries until the
original deadline. Rollback leaves no partial binding or handoff. Database failure refuses issuance
or consumption. Exercise racing browsers, timeout after commit and retries against different
workers.

Expire pending payloads and retry mappings at issuance + 60 seconds without grace. Purge expired
rows promptly with indexed cleanup. Every lookup enforces expiry even if cleanup lags. Deleting the
PAR row cannot cancel a ceremony already admitted or allow another redemption.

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
  equals 'app' or 'org' respectively, client_id/state/nonce are nonempty, scope contains the
  discrete openid token, both 43-character values match ^[A-Za-z0-9_-]{43}$, method = 'S256',
  expires_at = created_at + interval '60 seconds'. Response type is fixed to code at admission.
  Validate the exact configured issuer, client registration, callback and scope in the service.
  CHECK prompt IN ('omitted','none','login','create') for App, exclude 'create' for Org. CHECK
  max_age >= -1. Internal 'omitted' and -1 represent absent parameters; reject those literal wire
  inputs. Zero remains a request for fresh authentication. Index (expires_at).
- **par_contexts**: transaction_id bigint PRIMARY KEY REFERENCES the realm transaction's id ON
  DELETE CASCADE, issuer text, realm text, dpop_jkt varchar(43), prompt text, max_age integer,
  browser_digest bytea. Apply the same issuer/realm/thumbprint/prompt/max_age checks and CHECK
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

The original Location in a silent-success receipt includes the redeemable authorization code. Treat
this column as a temporary credential. Permit runtime reads only to Visa's bound retry handler via
its restricted DB access path. Cleanup needs expiry/key access only. Exclude values from
statement/bind logging, ORM inspection, APM, support exports and analytics. Restrict database
administration, replica and backup access to authorized operators; encrypt backups, audit access and
apply the deployment retention policy. Physical backup/WAL retention can exceed the live 60-second
window. Before serving restored data enforce the recovery fence and original deadlines. Test a retry
after redemption: the same browser receives the identical Location while PAR is live, but exchange
fails, with no second grant/session. A foreign browser cannot read the Location. Inspect configured
logging/export sinks with a synthetic code and verify backup permissions at deployment.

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
[waiting-slot decision](../../adr/root-login-establishment-boundary.md#waiting-slot-amendment-2026-10-16).
Open one actor-owned resolution without issuing a root or RP credential. The user may cancel or
select a full-access session for removal. Recheck capacity under the actor lock before promotion. A
further sign-in while that resolution is open is refused. Verify promotion, cancellation and racing
admissions without automatic eviction. Test immediately after the race and after grant expiry: zero
losing RP sessions/cookies, no usable losing grant after deadline and no other session evicted. This
disposal policy is scoped to login-only grants.

### Base sign-up and sign-in slot

GET /sign only renders the ordinary Rails form with its session-bound CSRF token. It performs no
slot allocation or signing. On POST /sign apply rate limits, then same-origin Rails CSRF validation
before any admission work. With browser cookies disabled the Rails session needed to verify the
submitted form token is missing: refuse locally, show “Cookie を有効にして、もう一度開いてください”
(Japanese recovery copy), and make no attempt or PAR request. A missing slot cookie on a valid first
POST is normal. Resolve the Base RP session on its authority next. For App, a live session returns a
localized no-store plain 403 without a Location, session change, new handle, attempt or PAR. For
Org, the existing 303 to the product landing applies. An expired or revoked session credential alone
does not take either branch. Fail closed on unavailable authority.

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

Exercise a fresh GET and assert zero slot Set-Cookie, signing calls or attempt writes. Test a first
POST with Rails cookies enabled and no handle, and another with Rails cookies disabled: only the
former may call PAR. Check the live-session early redirect even without a handle. Check the
successful Visa redirect sets the unsigned cookie with a full hour on first use and reuse. Force two
starts with the same handle on different workers; exactly one calls PAR. With independent first
POSTs cover both accepted-limit response orders. At the 30-minute deadline, reclaim a stale
exchanging row and verify its worker cannot commit. Cover cancellation versus completion, replay of
a stale restart ID, rollback before PAR, failed PAR without Set-Cookie, and mismatched state or
missing handle at callback. Repeat the competing-session checks with live, expired and revoked
credentials; an incoming sid tombstone still prevents issuance.

### WP7 acceptance for S-1 through S-4

| Case                                                                                                                | Required observation                                                                                                                                                                                                                                                      |
| ------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| A awaits PAR; B replaces A; A receives success, failure or timeout                                                  | A returns 303 to /sign/interruption. Inspect raw redirect and interruption responses for zero Set-Cookie. B's row, deadline and cookie survive either delivery order.                                                                                                     |
| Remaining time is one DB clock tick below, exactly at, or one tick above the exchange timeout plus commit allowance | Below: zero token requests. At and above: a single claim can exchange. Force final lock release just before and at expiry; success requires all checks and DB time strictly before expiry.                                                                                |
| Two workers receive the same callback; the second reads exchanging, then repeat after completion                    | One exchange claim and one session commit. The duplicate shows processing while exchanging. After completion only the exact live session may reach the product. Test missing, expired, revoked and different same-subject sessions; no duplicate response issues cookies. |
| Second start conflicts; refresh its landing page; submit a restart form that has since expired or been superseded   | The conflict redirects to GET /sign. Reload does not resubmit POST. The stale POST returns to GET without PAR or replacement; a fresh explicit submit is required. Repeat with a live target to verify atomic one-click restart.                                          |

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

### Admission limits and concurrency

Before decoding or verifying signatures, cap the PAR body at 32 KiB, form fields at 24, each JWT or
encoded JWK at 8 KiB, nonce at 64 characters and proof/assertion jti at 256 bytes. Apply limits also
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

### Browser binding and result handling

Base starts on a same-origin CSRF-protected POST. Generate independent high-entropy state and nonce,
a per-attempt PKCE verifier and pinned sender-key version. Store the attempt with its handle digest
and bind its callback to the same slot handle. Keep the current 30-minute server-side opaque-state
deadline for pending flows; distinguish it from the 60-second PAR lifetime. Preserve the existing
one-pending-attempt rule: an active attempt keeps the slot and later starts are refused.

Visa's authorization GET looks up the reference digest, then, under the Design D conditions,
atomically claims the validated PAR, binds the resulting transaction to the Visa browser and answers
303 to Auth. It renders no form and runs no script. Its browser session cookie cannot be supplied by
a URL. Auth separately establishes a host-only browser binding at admission; evidence includes the
parent transaction, generation and browser binding. Visa completion requires both the result and the
original Visa-browser binding. Cross-origin cookie sharing, caller-selected browser ids and raw
principal ids cannot substitute for these checks.

The credential POST and every continuation GET redirect with 303 directly to their validated GET
destinations. Sensitive pages have no-store/no-referrer, the page-specific script policy above and
no third-party assets/analytics. Redact request_uri, code, state, proofs and credentials from
edge/origin/APM logs. Jump is not on this path (see "Direct login transport"). There is no
credential-bearing POST forwarded across origins.

The Base callback requires the slot handle, an exact state match, mandatory matching iss, one code
or one error, and no duplicate security parameters. Only an eligible pending attempt can start
exchange under S-2. S-3 governs duplicates after the first claim. A nonce challenge may retry within
this single claim; a different callback cannot start another exchange. Validate ID token
nonce/signature/claims and active authority before committing the session and rotating its cookie.
Never accept an account link chosen by the browser. Clean the callback URL immediately and surface
failures without redirect loops.

This does not mathematically prove that the browser presenting a stolen PAR URI is the initiating
Base browser. FAPI sections 6.4/6.5 explicitly retain request/response leakage and browser-swapping
risks. Single consumption, one exchange per attempt, short code lifetime and strict leakage
prevention mitigate them; none is claimed to defeat every attacker-first race. Tests must model both
race orders and record residual outcomes. Claude must review this security argument before release;
if the required threat model demands eliminating this residual, an additional independently reviewed
initiator-confirmation protocol is required rather than a claim that PKCE/DPoP solves it.

### Time and silent authorization

| Object                          | Lifetime/validation                                                                                                                  |
| ------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------ |
| Base pending attempt            | Existing 30-minute state bound; never extends on reload                                                                              |
| PAR reference                   | 60 seconds from issuance until consumption by the first cookie-confirmed authorization GET                                           |
| Visa authentication transaction | Design cap 10 minutes from creation, also capped by pending-attempt deadline where available                                         |
| Credential challenge            | Existing method-specific shorter expiry, bounded by transaction; never reset indefinitely by navigation                              |
| Auth result                     | Existing 10-second RESULT_TTL; refuse repeat after root finalization                                                                 |
| Authorization code              | At most 60 seconds from issuance and never beyond parent authority                                                                   |
| Client assertion                | Design lifetime 60 seconds; one-use jti, issuer audience, fixed 30-second future iat/nbf tolerance; retain existing strict exp check |
| DPoP proof                      | Past age <=60 seconds and future offset <=30 seconds, plus nonce and replay checks                                                   |
| Access/ID token                 | exp=min(iat+existing 5-minute TTL, root expiry); expired/revoked root refuses issuance/use                                           |

Assert integer NumericDate values and ordering. ID token auth_time is the real ceremony time,
preserved across SSO; require auth_time<=iat and no impossible future value beyond skew, not
abs(now-auth_time)<=30. Validate requested max_age independently at Visa and Base. A valid prior
authentication may be hours old when no max_age requires reauthentication. Fixed leeway never
extends durable root-session authority or permits issuance from an expired session. Test future
offsets 10/29/30/31/61 seconds, past proof age 59/60/61, and each expiry just before, at and after
the boundary. Include root remaining lifetime shorter than five minutes.

For prompt=none, perform no credential or consent UI. With no reusable session return
login_required; with required consent, account choice or other interaction return the appropriate
interaction error. For an otherwise reusable session, the Visa authorization GET itself (a Design D
continuation) rechecks the live session, consent, freshness, `max_age` and all bindings, issues the
code in the same atomic transition and answers 303 to the Base callback. No page, form or script is
shown. This is not proof of user intent; Base initiation CSRF and browser-bound state/PKCE remain
required, and a callback whose state does not match the browser's pending attempt is refused by
Base. If cookies are unavailable, binding fails, the parent is not consumed; apply the terminal
bootstrap error contract. Browser tests cover existing sessions, missing cookies, foreign browsers
and true cross-site navigation. prompt=login/max_age=0 require a fresh ceremony. prompt=create
requires the existing registration and admission checks; if that workflow is unavailable, return an
explicit error and do not pretend a normal login fulfilled registration.

For prompt=none bootstrap completion, check PAR expiry first under lock using current DB time. If
expired, return a local generic 400 and issue no redirect from the expired record. If PAR and the
registered destination remain valid but the previously reusable session expired or was revoked
during bootstrap, return login_required with the original state and iss. Neither outcome creates
root or grant authority or issues a code. Exercise both deadlines independently and both expiring
together, including during a lock wait.

### Resolution of remaining decisions (2026-11-18)

The owner approved the scoped amendments recorded in the governing ADRs.

#### WebAuthn and continuation GETs (owner rule, 2026-11-18)

The owner withdrew the auto-submitting POST proposal. Only WebAuthn has the scoped script exception
above. The Visa authorization GET and Visa result GET are Design D continuation endpoints (see
"Target sequence"); the Auth admission GET exception is unchanged. Auth admission retains its
10-second window. Visa result retains its 10-second TTL and refuses repeat after finalization. Only
the Visa authorization GET returns the stored redirect up to PAR expiry. Test 9/10/11 and 59/60/61
seconds, expired Auth references and foreign browsers. Login pages enforce the script policy above,
`frame-ancestors 'none'`, `base-uri 'none'` and `form-action` limited to the page's own origin,
since the only remaining forms (Base start, Auth credential) post same-origin.

Accepted amendment to `adr/rp-oidc-state-and-return-target.md` decisions 1–6 for each migrating RP,
starting with Base: replace the large signed wire state with 32 CSPRNG bytes encoded as 43 unpadded
base64url characters. Store the validated return path, issuer, nonce, verifier, deadline and browser
binding server-side under that opaque reference. The pending record lives in Governance PostgreSQL,
not CookieStore. Index by state digest and bind to a separate opaque browser-cookie digest; compare
secrets in constant time. Persist only the state digest. A partial unique index on active attempts
per handle and RP enforces first-accepted-start-wins; claim the pending row atomically so replaying
an old cookie cannot restore it. Decision 2's expiry becomes a DB deadline, decision 3 uses a slot
handle at both start and callback, and decision 6's state signature retention no longer applies to
this profile (other JWT families still require retention). Do not embed the return path in the PAR
record. Preserve the ADR's 30-minute deadline, target-path validation and generic interruption page.
Callback compares state exactly to the browser's pending record and claims it atomically. No
JWT-state fallback in this profile. Migrate initiation and callback together; pre-cutover pending
attempts restart login. All subsequent enabled registrations migrate to this same state contract.
This is an accepted ADR amendment, not a claim that the current JWT-state decoder already accepts
opaque state.

#### Direct login transport: resolution of H-3/H-4

Selected design: exclude Jump from every Base FAPI login hop, including Base -> Visa authorization,
Visa -> Auth admission, Auth -> Visa result, and Visa -> Base success/error/cancel callbacks. This
applies to production, browser acceptance tests and standard conformance tests alike. No suite-only
route, rt-stripping ingress adapter or fallback to Jump is provided for this profile. Other
RP/product navigation remains under its existing Jump policy.

[FAPI section 5.3.3.2](https://openid.net/specs/fapi-security-profile-2_0-final.html#section-5.3.3.2)
requires the client's authorization request to carry only client_id and request_uri. Base sends
exactly these directly to the issuer-verified discovery authorization endpoint. Visa redirects
directly to the exact registered HTTPS callback with code/state/iss or error/state/iss under the
query response contract. Reject rt and duplicate security parameters on this profile's endpoints;
never accept an arbitrary onward URL. Internal Auth handoff/result targets come from server-side
realm/transaction configuration, not from a request-supplied redirect. Browser cookies and
transaction/evidence checks remain mandatory at each surface; eliminating Jump does not authenticate
a browser or a handoff.

Proposed scoped amendment to `adr/sign-in-path-continuation-protocol.md` decision 5 and its
cross-surface Jump rule: exempt this Base FAPI journey's fixed protocol endpoints, preserving all
other Design D controls, including the explicit Auth GET-consumption exception. Record the same
exception in the owning Jump/boundary checklist when implementation begins. This is a deliberate
change to the existing delivery contract approved by the owner; it is not an assertion that FAPI
categorically forbids every intermediary. We choose the direct path to avoid extra protocol
parameters, additional secret recipients and an unnecessary compatibility argument.

The reference has a fixed length independent of the PAR payload. Before issuance validate the actual
encoded authorization URL <=4,096 UTF-8 bytes and each other protocol Location <=4,096 bytes, or a
smaller configured ingress/proxy limit. These are local design limits, below
[CloudFront's 8,192-byte URL ceiling](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/cloudfront-limits.html).
Check optional fields, registered hostnames, Unicode/percent encoding and limit/limit+1 cases; fail
explicitly rather than truncate. The return target remains server-side and is not in state.

Acceptance: capture a sanitized browser trace proving all four direct hops, no Jump host and no rt;
exercise successful login, errors, cancellation, silent SSO and reload/races. Use the same public
endpoint/configuration for AS/client conformance tests; the suite may supply its own registered RP
but gets no relaxed protocol/security behavior. Browser end-to-end evidence remains separate from
suite results, since the suite does not prove the custom Auth ceremony or Base session commit. Test
Chromium, Firefox and Safari with same-site and truly cross-site test hosts, host-only cookies and
missing/foreign bindings. Direct routing must not bypass admission, rate limits, TLS, origin
restrictions or security headers previously supplied by Jump.

#### Key operations and failure handling

Keep the accepted one-signing-key-set-per-repository policy. Production signing uses each owner's
KMS RSA_3072 key with PS256; development/test use isolated fixtures. KMS implementation is currently
deferred in the ADR, so provisioning and integration evidence remain explicit deployment gates. No
exported production signing key or algorithm/local-signing fallback on KMS failure. Jump retains its
documented Workers-secret exception; restrict administrators and exercise PS256 interoperability.

Selected rotation policy: after cutover, the old private key signs nothing, including DPoP for
existing grants. Do not reinterpret the single-active-key ADR to allow indefinite retiring-key
signing. This trades a controlled restart of in-flight logins/refresh grants for a simple authority
boundary. [RFC 9449](https://www.rfc-editor.org/rfc/rfc9449.html#section-10) binds a code to its
sender key; changing a kid, client-authentication key or JWKS does not rebind that code or an
existing token. A fresh PAR/PKCE/nonce/state authorization is required for the new sender key.

Planned Governance rotation follows this ordered, coordinated procedure:

1. Publish the next public key and register it for client authentication, wait the maximum
   configured JWKS cache lifetime, and verify consumers. It is not yet an active signing key.
2. Pause new starts and new token/resource operations for the affected repository key; the signing
   barrier also covers every other JWT purpose sharing that key. Fence all workers with a durable
   signing-generation barrier. Drain outstanding signing/network operations within their configured
   deadline; unknown outcomes are failures requiring reconciliation. Do not claim atomic cutover
   across KMS, workers and Visa without this explicit quiescent interval.
3. Invalidate Governance pending attempts for the old generation. At Visa disable PAR/code issuance
   and redemption for the affected registered clients and old jkt; revoke their old-key code,
   access-token and refresh-grant authority. Keep an issuer/client/jkt deny record to reject proofs
   already signed before cutover. Stateless token validation alone is insufficient: AS and resource
   servers must consult the authoritative revocation status, refusing service if it is unavailable.
   Cover every affected client/realm because the signing key is repository-wide. Wait for all
   enforcement nodes to acknowledge; remaining old-key lifetime is not a substitute for
   acknowledgement.
4. Remove the old private key's signing permission and verify denial from all workloads. Switch the
   single active signing generation to the new key, then resume new starts. In-flight callbacks from
   the old attempt fail generically and offer a fresh login; no transparent rebind or retry of a
   code.
5. Retain the old public key for validating legitimately outstanding token families until their
   actual maximum lifetime plus allowed skew/cache propagation has elapsed. Public-key retention
   does not override grant revocation or authorize new signatures. Remove the retired private key
   according to the approved retention/destruction runbook; do not restore it as an outage fallback.

Refresh support requires implementation and verification, but grants interrupted by rotation require
fresh authorization rather than old-key signing or silent sender-key migration. Base's
already-committed local session does not depend on retaining this DPoP key; ordinary rotation need
not end that session. Compromise is different and is handled by stopping, not by continuity (owner
decision, 2026-11-18). On suspected or confirmed compromise of a signing key: stop login, token
issuance and token acceptance for every surface that trusts that key; disable the key; revoke
affected authorities; invalidate sessions derived from potentially forged evidence. Service resumes
only after a new key is provisioned and the incident review allows it. There is no standby key, dual
signing or degraded mode that keeps the service running during compromise. If any planned cutover
step fails, stay paused; resume only after reconciliation, never dual-active signing. This procedure
is a local operational policy, not a FAPI-mandated rotation algorithm. Record it as an explicit
clarification to the signing ADR before implementation. Measure its service interruption and test
partial failures, stale workers, pre-signed proofs, callback races and refresh attempts.

#### Authorization URL leakage and release evidence

The browser carries only the reference. A stolen request_uri can be presented first in another
browser: that browser can obtain its own Visa browser binding, so first-consumer binding alone does
not prove it is the initiating RP browser. Cookie/state checks refuse a direct foreign callback, but
an attacker who also controls forwarding of a valid response can create browser-swapping/login-CSRF
risk. DPoP prevents redemption without the RP key; it does not stop the legitimate RP redeeming a
response associated with the wrong browser ceremony. Do not label this case as only denial of
service.

Explicitly include Cloudflare Workers Logs, Logpush and WAF/Firewall Events in the sink audit.
Exclude whole query strings and Location values on Base start/callback, Visa, Auth and Jump from
CDN/WAF/load-balancer/access/APM/error/analytics capture; also exclude request bodies carrying
credentials/proofs. Check actual sinks with synthetic canary values and verify that no login request
reaches Jump. Rails parameter filtering alone is insufficient. Use no-store/no-referrer on every
relay and error, no third-party assets, no query reflection in errors, and a clean final URL. These
measures cannot recall URLs already copied into history, extensions, screenshots or external logs.
Rate limits, 60-second PAR expiry and atomic one-use consumption reduce exposure, not eliminate it.

Logging policy is enforceable at the first collecting layer, not a later retention filter. On all
login routes disable query/Location/body capture in CDN, WAF, load balancer, application, trace,
error and support-session recording. Allowlist only route template, status, timing and an unrelated
random correlation id. If a platform cannot suppress sensitive capture, disable that capture or
exclude it from the route before launch; restricted log access alone is insufficient. Include raw,
URL-encoded and base64url canaries in an isolated acceptance environment and inspect all configured
sinks, including failure/retry paths. No real credentials enter verification artifacts.

Callback processing returns a 303 to a clean same-origin page after success or rejection; no HTML
with analytics is rendered at the sensitive URL. Authorization/form pages have no external assets or
outbound links; sensitive responses use no-store and no-referrer from first response onward. This
reduces onward disclosure but cannot erase browser history or defend a compromised browser. An
observed real URL leak triggers a route/logging stop, pending-attempt/code/grant invalidation using
internal identifiers, access audit and retention cleanup under the incident policy. Suppress secret
values in the alert itself. Do not assume deleting a log revokes the leaked authority.

Test attacker-first and victim-first PAR consumption, response forwarding, foreign/missing cookies,
replayed result/code, state replacement and callback races with two isolated browsers. Record
observable outcomes and the FAPI sections 6.4/6.5 residual assumptions. Release requires Claude
review of that argument, successful mandatory conformance tests and explicit owner acceptance of the
remaining leakage assumption. If eliminating that residual is required, stop for a separately
reviewed initiator-confirmation design; do not invent an unreviewed browser-binding guarantee.

### Implementation review handoff

Review this spec and its diff, the referenced ADRs, Jump issuer/verifier/handler and the TLS
backlog. Do not implement or amend accepted ADRs. Report severity, exact section, concrete attack or
failure, required correction and whether each item blocks implementation or deployment. Focus on the
continuation-GET and opaque-state amendments; shared-key token injection and retirement; PAR expiry
and atomic consumption; direct navigation without Jump and post-cutover rejection of old-key proofs;
attacker-first URL leakage; and FAPI mandatory requirements. Distinguish local policy choices from
normative clauses. Current validation is documentation/serialization review only; there is no
passing runtime or conformance result. This handoff does not itself constitute Claude approval.

Review findings and dispositions are recorded in
[the Claude review record](claude-review-2026-11-18.md). The owner supplied the subsequent Claude
review and decisions recorded there. H-3/H-4/M-5 now have selected design resolutions in the
preceding sections and the review record; ADR acceptance, implementation and verification remain
gates. No approved exception to mandatory FAPI requirements is introduced.

### Remaining implementation readiness gates

The sign-up/sign-in cutover may precede step-up. Overall migration completion requires the
[mandatory step-up follow-up](../../docs/backlog/2026-11-18-base-step-up-fapi-migration.md): WP1
inventories protected operations before suspension, and AC-9 remains open through FAPI verification
and reactivation on both hosts.

The protocol choices above are concrete; these external/operational prerequisites remain open:

- Execute the direct-navigation, leakage and key-cutover tests above; provision the CloudFront
  TLS1.3 policy and origin protections from the backlog.
- Provision each repository's PS256 signing key. Exercise signing-key rotation and incident
  operations. Measure RSA signing and KMS capacity and failure behavior.
- Identify an enrolled test account and a user-verified passkey (aal2) for the preferred ceremony.
- Map the full FAPI profile to AS/client/resource-server tests. No conformant runtime is claimed.
- Review the FAPI-described residual browser-swapping threat and preserve negative test evidence.

## Standards profile and decisions

| Contract              | Design requirement                                                                                                                                                                                                                    | Verification                                                                            |
| --------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------- |
| FAPI 2.0              | Authenticated PAR mandatory; `redirect_uri` required in the PAR body; browser supplies only client_id and request_uri                                                                                                                 | Reject direct parameter requests and tampering; expired/cross-client PAR                |
| PKCE                  | S256 required; verifier bound to exact code                                                                                                                                                                                           | Missing, malformed, mismatched and downgraded verifier/challenge                        |
| RP authentication     | private_key_jwt; pinned registered keys; `aud` is the Visa issuer identifier; bounded expiry and replay-protected jti                                                                                                                 | Wrong audience/client/key/alg, replay, key rollover                                     |
| Sender constraint     | DPoP chosen for initial deployment; require dpop_jkt binding at PAR/code, proof at token and resources                                                                                                                                | htm/htu/iat/jti/nonce/jwk/ath validation and replay/cross-key rejection                 |
| Algorithms            | **PS256 only, no exceptions**: ID token, access token, client assertion and DPoP proof. RS256, ES256, EdDSA, `none` and HS* are refused                                                                                               | Each other `alg` refused at every verifier; discovery lists only PS256                  |
| Clock skew            | Existing fixed 30-second allowance (`adr/jwt-validation-and-key-risk-decisions.md`); FAPI requires accepting up to 10 s future `iat`/`nbf` and refusing beyond 60 s, which 30 s satisfies                                             | Frozen-clock tests at 10 s, 30 s, 31 s and 61 s future                                  |
| Token lifetimes       | Access token 5 min (`SecurityTokenLifetimes::OIDC_ACCESS_JWT_TTL`, ceiling 15 min for App and ~5 min for Org per `adr/token-lifetime-policy-by-surface.md`); ID token 5 min (`OIDC_ID_TOKEN_TTL`); both capped by root session expiry | Issued `exp = min(iat + TTL, root_expiry)`; refuse expired root authority               |
| OIDC                  | See "OIDC request and ID token profile"                                                                                                                                                                                               | Wrong realm/issuer/audience/nonce/acr and algorithm substitution                        |
| Redirects             | Exact pre-registered HTTPS URI, no fragment/wildcard; 303 to GET after user interaction (see "Target sequence")                                                                                                                       | Unregistered URI never redirects; redirects never replay credential-bearing POST bodies |
| Issuer identification | **`iss` is mandatory** in every authorization response, success and error (RFC 9207); discovery sets `authorization_response_iss_parameter_supported: true`; Base refuses a response without `iss` or with a different one            | Missing, empty, wrong-realm and duplicated `iss` refused before code exchange           |
| Refresh               | Implement FAPI AS no routine rotation rule; exceptional migration allows retry window; RP supports rotation                                                                                                                           | Sender binding, expiry/revocation and migration race tests                              |
| Metadata              | Advertise only implemented behavior; pin supported profile and algorithms                                                                                                                                                             | Endpoint/discovery consistency plus conformance suite                                   |
| TLS                   | Terminated at Amazon CloudFront with TLS 1.3 only, including the Base-to-Visa back channel; origin leg verified TLS; tracked in `docs/backlog/2026-11-18-cloudfront-tls13-for-fapi.md`                                                | External endpoint checks and proxy/header spoofing tests                                |

### OIDC request and ID token profile

These rules make OIDC Core concrete for this profile. Parameters are validated at PAR; a refusal
there uses the RFC 9126 / OAuth error response and never redirects. Invalid authorization parameters
normally return HTTP 400; preserve protocol-specific authentication, throttling and
service-unavailability status codes instead of forcing every failure to 400.

- **`scope`.** Must contain `openid`; a request without it is `invalid_scope`. Base requests
  `openid` only in the first slice. Any scope outside the client's registered allowlist is
  `invalid_scope`, not silently dropped.
- **`sub`.** The Governance account's public identifier, per
  `adr/access-is-a-pure-openid-provider.md` (2026-11-15): `Client.public_id` in the App realm,
  `Operator.public_id` in the Org realm. The realm is given by `iss`, not by a prefix. Subject type
  is public (pairwise is not adopted,
  `adr/oidc-dynamic-registration-and-pairwise-subject-non-adoption.md`). `sub` is never reassigned,
  never an email or telephone, and identical across sessions and clients. Base keys its account link
  on (`iss`, `sub`) only. Gap: `oidc_token_exchange_coordinator.rb` and
  `oidc_access_token_authenticator.rb` still build `<prefix>_<public_id>`; align them with the
  decision before enabling the profile.
- **`auth_time`.** Always present in the ID token for this profile: the time of the Auth ceremony
  that established or re-established the root authority, not the token issuance time.
- **`acr` ("required auth context").** The phrase means the `acr` claim. UMAXICA-local ceremony
  labels (no NIST assurance claim) are `aal1` and `aal2`. Visa derives `acr` from the verified
  ceremony (user-verified passkey: `aal2`; email OTP, telephone OTP or Google-only: `aal1`) and
  records the method in `amr`. The ID token codec's fallback to `aal1` when no value is supplied is
  removed for this profile: a missing ceremony result is a failure, not `aal1`. Base sends no
  `acr_values` in the first slice and refuses an ID token whose `acr` is absent or outside {`aal1`,
  `aal2`}. Base keeps step-up requirements enforced while its step-up flow is disabled.
- **`max_age`.** Supported. When `now - auth_time > max_age`, Visa requires a new Auth ceremony
  before issuance; `max_age=0` behaves like `prompt=login`. Base does not send it in the first
  slice.
- **`prompt`.** As `adr/oidc-authorization-request-profile.md` point 4: App `none`, `login`,
  `create`; Org `none`, `login`. `prompt=none` without a reusable Visa session returns
  `login_required` to the registered redirect_uri with `state` and `iss`. Any other value or
  combination is HTTP 400 `invalid_request` at PAR.
- **Visa root reuse at `/oauth/authorize`.** When `prompt` is omitted, an eligible active same-realm
  Visa root bound to a usable browser/device session may satisfy the interactive authentication
  request for a registered same-site client when its allowed scopes and requested authentication
  context are met.
  `prompt=login`, an unmet step-up/`acr` requirement, exceeded `max_age`, and a stopped, expired or
  otherwise unusable root continue through the Auth ceremony. Do not silently downgrade these
  requests. `prompt=none` keeps its existing behavior. See the [root-login boundary](../../adr/base-auth-ceremony-and-seven-rp-boundary.md)
  and [OP/RP responsibility separation](../../adr/op-auth-rp-authentication-responsibility-separation.md).
- **`nonce`.** Required in PAR; echoed unchanged in the ID token; Base compares it with the value
  bound to its browser at initiation.
- **ID token validation at Base.** PS256 signature against the pinned Visa JWKS, `iss` exact match,
  `aud` names only the Base client, any supplied `azp` matches it, nonempty device-session `sid`,
  `exp`, `iat`, `nonce`, `auth_time` present and `acr` allowlisted. Apply the distinct temporal
  rules below; historical auth_time is not required to be near the current time.
- **Not supported.** `request` and `request_uri` from the client side (JAR), the `claims` parameter,
  `id_token_hint`, and `response_mode` other than the default `query`. Each is refused at PAR.

DPoP and client assertion use the same repository-wide signing key (see "DPoP trust boundaries");
each verifier still enforces its own purpose through `typ`, endpoint and claims. Keep the RP private
key in KMS, scoped per repository and environment. Register public keys out of band; untrusted JWT
jku/x5u must not trigger arbitrary network retrieval. Define rotation overlap, cache expiry,
incident revocation and bounded network retries before launch.

Do not assume generic OAuth/OIDC implies FAPI conformance. Do not add JARM or signed request objects
solely because they are commonly associated with FAPI; the Security Profile and Message Signing
extension have distinct requirements. If non-repudiation is required, evaluate Message Signing as an
explicit additional scope.

The owner requires FAPI first for Base App and then for every other first-party Visa RP registration
across App and Org. Inventory the full registry, including Core, Palm, Edit and Warp. Enable only
migrated registrations. Each must enforce authenticated PAR, code + PKCE S256, private_key_jwt, DPoP
and issuer validation through every entry point. Delete superseded Visa/RP login handlers,
front-channel ID-token issuance and callback branches, legacy registration options and compatibility
switches during implementation. Remove fixtures and tests that require successful legacy login. Keep
rejection coverage at the supported endpoint. Shared helpers used by the FAPI path remain in scope
for reuse. An unmigrated RP stays disabled until its browser journey and applicable conformance
checks pass. Record results per registration. Base passing proves only the first milestone;
completion requires every target registration to pass or be retired. Fetch discovery from the
trusted issuer, verify exact issuer equality and use validated metadata endpoints. Publish only
supported capabilities.

## Repository decision conflicts to resolve in the implementation change

- The owner reaffirmed the 2026-11-18 decision to use only PS256, as specified in
  adr/cosmos-jwt-ps256-and-op-signing-in-aws-kms.md. Visa advertises only PS256 for ID tokens.
  [OIDC Discovery 1.0 §3](https://openid.net/specs/openid-connect-discovery-1_0.html#ProviderMetadata)
  requires OPs to support and advertise RS256 for ID tokens. Record the omission as a known
  specification deviation. Limit OIDC claims to the individual Core features verified for this
  profile. The
  [FAPI 2.0 Security Profile §5.4.1](https://openid.net/specs/fapi-security-profile-2_0-final.html#name-general-requirements)
  permits PS256. Its applicable mandatory requirements still need independent verification.

- adr/oidc-authorization-request-profile.md and
  adr/oidc-authorization-code-only-implicit-and-hybrid-non-adoption.md contain a Base id_token
  exception. Amend the owning decisions with the Base code/PAR contract and coordinated rollout.
- adr/root-login-establishment-boundary.md and session-issuance rules retain root/RP establishment
  ownership and after-commit requirements. Trace current controllers/services before reusing them.
- Existing query-only error helpers and direct unsupported-type redirects must use the selected
  direct-delivery contract; Jump mediation is excluded from this Base FAPI path. Validate client/URI
  before delivery; reject duplicate security parameters before trusting a target.
- The earlier query-mode error change is not permission to return successful id_token responses
  through query. No implicit or hybrid successful issuance is in this design.

## Threats and required controls

| Attacker action/failure                                 | Required observable outcome                                                         |
| ------------------------------------------------------- | ----------------------------------------------------------------------------------- |
| Substitute client, realm, redirect or PAR fields        | Refusal before allocation or delivery to attacker                                   |
| Swap Auth result between browsers/accounts/transactions | Refusal; no root/RP cookie, grant or success audit                                  |
| Replay request_uri                                      | Bound browser gets the original Location before exp, with one transaction           |
| Replay code, result, assertion or DPoP proof            | Refusal; no additional authority                                                    |
| Race two completions or redemptions                     | Exactly one durable issuance/redemption                                             |
| CSRF login or fix an existing session                   | Browser binding, Rails CSRF and session rotation enforced                           |
| Forge proxy headers or manipulate issuer                | Canonical configured origin and trusted proxy enforcement                           |
| SSRF via keys/metadata                                  | Registered destinations, TLS verification and connection-time controls              |
| Lose Valkey/Postgres/Governance or signing key access   | Explicit failure with no partial success or fallback identity                       |
| Leak URLs/logs/traces                                   | No credential/proof/code/state payload logging; no-store/no-referrer and clean URLs |
| Abuse credential or account discovery                   | Rate limits, generic refusals, credential challenge binding                         |
| Revoke parent authority mid-login                       | Recheck at final mutation and exchange; no stale authority promotion                |

FAPI protects protocol interactions; credential ceremonies still need phishing resistance and
account-recovery controls. Prefer a user-verified WebAuthn passkey (aal2) for the first slice. If an
OTP method is chosen, explicitly document its phishing/relay risks and rate limits. Do not
manufacture an authenticated principal or stub proof verification in the end-to-end acceptance test.
Enrollment/recovery provisioning is a concrete prerequisite.

### Discovery contract for enabled first-party issuers (N-9)

Publish require_pushed_authorization_requests=true, pushed_authorization_request_endpoint equal to
the realm's canonical absolute HTTPS PAR URL, dpop_signing_alg_values_supported=["PS256"],
token_endpoint_auth_methods_supported=["private_key_jwt"],
token_endpoint_auth_signing_alg_values_supported=["PS256"],
id_token_signing_alg_values_supported=["PS256"], subject_types_supported=["public"], and jwks_uri
equal to the issuer's configured absolute HTTPS public signing-key URL. Also publish
code_challenge_methods_supported=["S256"], authorization_response_iss_parameter_supported=true and
response_types_supported=["code"]. Assert exact types, array membership and endpoint/issuer mapping
through the public metadata URL. Exercise advertised PAR/code/DPoP and reject direct authorization,
Bearer downgrade, legacy client auth and cross-realm substitution on every enabled registration.
Publish this profile only when the routes actually enforce it.

### Migration file inventory (N-6)

Paths are repository-relative. WP1 must trace callers/tests across every remaining RP before
deletion.

| Repository and file                                                                                                                       | Disposition and reason                                                                                                                                                              |
| ----------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Governance app/values/oidc_state_jwt.rb                                                                                                   | Remove signed-state codec and callers when registration migrates to opaque state.                                                                                                   |
| Governance app/controllers/concerns/oidc_sso_initiator.rb                                                                                 | Replace legacy start with authenticated PAR and persisted pending attempt.                                                                                                          |
| Governance app/controllers/concerns/oidc_callback.rb                                                                                      | Replace browser ID-token branch with code exchange and fenced local commit.                                                                                                         |
| Governance and Access app/values/oidc_client_stores_static_client_store.rb                                                                | Keep ordinary redirect URIs; disable step-up registration and legacy response/auth settings at cutover.                                                                             |
| Governance config/routes/base.rb and app/controllers/base/{app,org}/verification/completions_controller.rb                                | Fence verification starts, outstanding completions and direct returns. Verify they issue no freshness or privilege, while the original ordinary callback completes sign-up/sign-in. |
| Governance app/controllers/base/{app,org}/verifications_controller.rb and app/controllers/concerns/verification_base.rb                   | Disable step-up start/return at cutover. Fail closed on protected operations and old pending returns.                                                                               |
| Governance app/values/rp_step_up_cell_registry.rb, app/values/oidc_rp_surface_map.rb and Access app/values/auth_boundary_authority_map.rb | Disable step-up bindings until a separate FAPI migration. Preserve the canonical login callback and exercise sign-up and sign-in on both registrations.                             |
| Access app/values/oidc_discovery_document.rb                                                                                              | Replace metadata values and test them against enforcement.                                                                                                                          |
| Access app/services/valkey/auth_state/authorization_code_store.rb                                                                         | Delete Valkey authorization-code transport and redemption callers.                                                                                                                  |
| Access app/services/valkey/auth_state/opaque_admission_store.rb                                                                           | Retain purpose-bound internal ceremony admission transport and its expiry checks.                                                                                                   |
| Access app/controllers/concerns/sign_oidc_logout.rb                                                                                       | Retain RP-initiated logout and its id_token_hint. Authorization PAR still rejects id_token_hint.                                                                                    |

## Implementation work packages

1. Reproduce current Base rejection and unavailable boundaries through public endpoints; record
   sanitized evidence. Inventory existing test credentials, routes, keys, cookie origins and
   proxies. Resolve the readiness gates above before implementing dependent behavior.
2. Amend Base client/profile decisions and define exact schema/state ownership. Add migration and
   rollback plan where durable bindings are missing. Enumerate required environment keys by name.
3. Implement authenticated PAR and DPoP/client-auth enforcement. Add metadata only when implemented.
4. Restore Auth admission plus one complete credential method. Preserve CSRF, browser binding,
   throttles, cancellation, expiry and account-state checks.
5. Wire the Visa result continuation GET to existing ownership boundaries. Prove atomic root
   finalization and code issuance, retries, revocation and session-limit failures.
6. Implement authorization-code exchange and sender-bound issuance. Resolve refresh rules and client
   assertion audience with both repositories, including key migration.
7. Migrate ordinary Governance Base sign-up/sign-in start and callback together and disable legacy
   step-up. Store verifier/nonce/state server-side; validate tokens before committing an RP session;
   make failure pages actionable.
8. Run real-browser normal and negative journeys, concurrency/failure injection, related regression
   suites and OpenID conformance suites. Claude reviews source and evidence against this document.
9. Enable the ordinary login slice only after its applicable acceptance and operations gates.
   Complete the overall migration only after verified App and Org step-up reactivation (AC-9). Local
   commits are the authorized delivery mechanism; do not push from this task.

Dependencies are sequenced by acceptance, not a requirement to commit a fixed number of files.
Implementation may span repositories; every repository records its own tested commit.

## Acceptance and evidence

| ID   | Required observation                                                                                       | Current disposition |
| ---- | ---------------------------------------------------------------------------------------------------------- | ------------------- |
| AC-1 | Base App browser reaches authenticated product after a real Auth ceremony                                  | Open                |
| AC-2 | PAR, private_key_jwt, PKCE S256 and DPoP are mandatory on profile path                                     | Open                |
| AC-3 | Callback verifies state/browser/issuer/ID token and commits one RP session                                 | Open                |
| AC-4 | All threat-table refusal/race/crash cases preserve authority invariants                                    | Open                |
| AC-5 | Base passes first; every remaining RP is migrated and verified or retired                                  | Open                |
| AC-6 | All applicable mandatory FAPI checks pass; record profile/suite versions and scoped OIDC feature results   | Open                |
| AC-7 | Keys, TLS, proxy, clocks, credential provisioning and recovery are operationally verified                  | Open                |
| AC-8 | Design has source references, traceable gaps and implementation/review handoff                             | Design delivery     |
| AC-9 | Base App and Org step-up runs on FAPI again; protected operations and refusal cases verified on both hosts | Open                |

Implementation test targets include existing
test/integration/visa_authorization_start_boundary_test.rb,
test/services/oidc_token_exchange_boundary_test.rb,
test/services/oidc/token_exchange_service_test.rb, test/services/oidc_client_assertion_jwt_test.rb,
test/lib/dpop_proof_verifier_test.rb, test/services/dpop/request_verifier_test.rb,
test/services/dpop/jti_replay_guard_test.rb, test/services/oidc/discovery_document_test.rb. Inspect
these before extending them; preserve meaningful failure assertions. Add real public-boundary tests
for PAR, browser ceremony, completion and Base callback. Unit tests alone cannot establish AC-1 or
standards conformance.

Record exact commits, environment/profile, test commands, pass/fail counts and unverified cases.
Keep logs and artifacts sanitized. Include a browser sequence proving the credential ceremony,
callback exchange, clean landing URL and persisted authenticated session. Repeat with a second
browser to prove isolation and with expired/replayed/wrong-client data to prove refusals.

Additional acceptance cases for AC-2/AC-4/AC-6 include wrong realm/client, malformed references,
expiry after lock waits and simultaneous authorization GETs before and after cleanup; callback races
across tabs/browsers; DPoP header/body thumbprint mismatch, RSA private members, missing ath, replay
on different workers and nonce challenge before code consumption. Exercise existing-session
prompt=none with real browser navigation. Record request-leak races as security evidence, not as a
blanket claim that all browser swaps are prevented.

## Claude review handoff

Review each ownership boundary and show the code enforcing its invariant. Challenge whether a second
browser, realm, tab or RP can reuse a valid reference; whether rollback leaks a session; whether
stale parent authority passes; whether a sender-constrained token becomes Bearer. Check that tests
reach production controllers and do not stub away the security control. Compare against pinned
standards clauses, metadata and actual rejection order. Report unresolved findings by severity,
affected path and reproducer. A green suite does not close a security finding.

## Primary standards

- FAPI 2.0 Security Profile final: https://openid.net/specs/fapi-security-profile-2_0-final.html
- OpenID Connect Core 1.0 errata set 2: https://openid.net/specs/openid-connect-core-1_0.html
- OAuth 2.1 tracked draft: https://datatracker.ietf.org/doc/draft-ietf-oauth-v2-1/
- PAR, RFC 9126: https://www.rfc-editor.org/rfc/rfc9126.html
- PKCE, RFC 7636: https://www.rfc-editor.org/rfc/rfc7636.html
- DPoP, RFC 9449: https://www.rfc-editor.org/rfc/rfc9449.html
- OAuth Security BCP, RFC 9700: https://www.rfc-editor.org/rfc/rfc9700.html

Standards references are design inputs. Implementation must recheck the pinned edition and record
conformance-suite version and results.

### Following OAuth 2.1 to its final RFC

The pinned draft is a moving target; the design is meant to follow the final RFC without a redesign.

- Rely only on behavior that OAuth 2.1 shares with published RFCs: Code + PKCE (RFC 7636), exact
  redirect URI matching and no implicit or password grant (RFC 9700), PAR (RFC 9126), DPoP
  (RFC 9449) and issuer identification (RFC 9207). Do not adopt anything that exists only in a
  draft.
- Cite clauses through the published RFCs where possible and keep draft-only citations in one place,
  this section, so a version change touches one list.
- On each new draft and on RFC publication: diff it against the pinned version, list changed MUST
  and SHOULD statements, record the impact (none / spec change / code change) in this document, then
  move the pin. A change that would weaken a FAPI requirement is not adopted.
- The trigger is checked when the conformance suite version is updated and at least once per
  quarter.

## Additional review acceptance criteria

| Case                                                        | Required observable state                                                                                                                                                                                                                                                                                              |
| ----------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| A exchanges while B starts in the same slot                 | B is rejected before PAR and changes no cookie or slot. A can commit its session once.                                                                                                                                                                                                                                 |
| Logout arrives between exchange and session commit          | Verified sid tombstone wins; no live session survives either ordering. Other device sessions remain active.                                                                                                                                                                                                            |
| Exchange before authentication                              | Even valid client, PKCE and DPoP yield no code redemption or token.                                                                                                                                                                                                                                                    |
| Ceremony takes longer than 60 seconds after PAR consumption | A still-live parent can issue a fresh code at finalization with its own exchange window.                                                                                                                                                                                                                               |
| Lock wait crosses expiry                                    | Post-lock clock_timestamp() refuses without new transaction, grant or deadline extension.                                                                                                                                                                                                                              |
| Root commits but cookie/303 is lost                         | Result replay refuses. Restart may need full authentication. Unused code expires; expire unredeemed transaction authority, keep an existing SSO root intact. A newly created unconfirmed root counts toward session limits until normal expiry/revocation; never evict another session solely on an unconfirmed retry. |
| Two browsers use one URI via CloudFront                     | Both reach origin, only the bound browser resumes, neither receives the other's Location or cookie.                                                                                                                                                                                                                    |
| Live or retained id_token rows at migration                 | Legacy writes are fenced and incompatible authorization state is invalidated and cleared before installing the code-only CHECK.                                                                                                                                                                                        |
| Failover after consume, logout or DPoP use                  | Promoted authority rejects spent codes, revoked sessions and repeated proofs; if durability is uncertain admission/acceptance stays stopped until reconciled.                                                                                                                                                          |
| Both browser POST paths                                     | Real Chromium, Firefox and Safari complete Base start and Auth credential POST through final destination; CSP permits navigation, subsequent cross-origin requests are GET without credential body.                                                                                                                    |

H-1 remains an interoperability question. Test the existing self-only form action first. If a
browser blocks a required redirect, review the smallest page-specific destination policy with
credential disclosure risk before enabling it. Keep same-origin action, Origin and CSRF checks.

**Owner recovery decision (2026-11-18).** Verify the promotion target contains all acknowledged
security commits, including replay and logout records, before continuing existing sessions. If
consumption or revocation history cannot be positively verified after recovery, stop affected
admission, exchange, refresh and session/token acceptance. Fence the old primary and the affected
authority generation outside the potentially stale store. If the impact cannot be isolated, widen
the stop to all trusting surfaces. Invalidate affected pending attempts, codes, grants, refresh
credentials and OP/RP sessions. Ensure every verifier rejects the old generation and outstanding
proofs can no longer pass replay checks before reopening. Require a fresh authentication ceremony
for affected users; silent SSO with an old root cannot recover access. A healthy DB connection or an
elapsed timeout alone is insufficient. Exercise both the verified-history promotion and the
uncertain-history forced reauthentication cases. Apply the same rule to Valkey auth_state admission
payloads, reference indexes and consume records. Fence readers and writers before reopening after
promotion. With uncertain history, invalidate the affected namespace/generation and in-flight parent
transactions and require fresh authentication. Prove a pre-promotion admission cannot be consumed on
the recovered authority.

## Delivery verification record

The document was checked against the baseline implementation and official standards by separate
read-only flow and standards investigations. Local links and referenced test paths are checked
during delivery. No runtime implementation or browser acceptance was performed for this design-only
assignment. The previous conversation's 28 passing tests concern rejection handling and are not
evidence of functioning login or FAPI conformance.

The 2026-11-18 refinement passed git diff --check, document-structure/reference checks and a
synthetic serialization size calculation. Claude performed a read-only review; see the linked review
record for findings, corrections and open blockers. No runtime tests were run in this turn.

The subsequent H-3/H-4/M-5 design refinement selects direct navigation, capture suppression and no
retiring-key signing. The subsequent owner review is recorded in the review file. Runtime behavior
remains unchanged.

## Base refresh issuance amendment (owner approved, 2026-11-20)

The Base App and Org code exchanges issue a Refresh Token and its lifetime alongside the DPoP-bound
Access Token. This supersedes the login-only grant and original-key refresh policy above for these
two clients. Use the existing confidential OAuth refresh lifetime capped by the Visa root. The code
exchange persists the refresh digest atomically with the grant. Refresh requires client
authentication and DPoP, retains the same refresh credential, and binds the next access token to the
proof key. A stopped root or revoked grant refuses refresh.

When a code on the same device has strictly newer verified authentication than a previous
refresh-enabled grant, the exchange can retire that grant before issuing the replacement, in the
same transaction. A code at the same authentication time must wait for the old grant and its
access-token acceptance window to expire. The existing handling of expired login-only grants still
applies. Governance remains on `session_status` for periodic checks during this rollout.
