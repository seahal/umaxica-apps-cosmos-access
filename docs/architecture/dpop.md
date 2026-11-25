# OAuth 2.0 Demonstrating Proof of Possession (DPoP)

Visa's APP/ORG OAuth endpoints support DPoP according to each grant's contract. Those registrations
do not create local Access RP callback or API surfaces. Auth owns credential
ceremonies; Visa owns token issuance and verification. Former Base, Core, COM, Palm and Sign route
examples below are historical and are not current Access endpoints.

## Specification

The DPoP implementation in this application is based on the following specifications:

- **RFC 9449 — OAuth 2.0 Demonstrating Proof of Possession (DPoP)**:
  <https://datatracker.ietf.org/doc/html/rfc9449>
- **RFC 7638 — JSON Web Key (JWK) Thumbprint**: <https://datatracker.ietf.org/doc/html/rfc7638>

## Purpose

DPoP binds access tokens to a client-generated asymmetric key pair. Even if an access token is
intercepted, it cannot be used without the corresponding private key. The client proves possession
of the private key by signing a DPoP proof JWT on each request.

## Design Decisions

- **JTI replay detection is not applied at the access token level.** DPoP proof validation on API
  requests is stateless (signature + htm + htu + iat + ath + cnf.jkt). No per-request database
  write. `Dpop::RequestVerifier` constructs `Dpop::ProofValidator` with `record_jti: false`, so the
  `jti` claim is still required but its uniqueness is not persisted.
- **JTI replay detection is applied to refresh token, step-up, login, and token-exchange
  operations.** These are low-frequency and security-critical, and call `Dpop::ProofValidator`
  directly with the default `record_jti: true`.
- **The replay store is relational, not Redis.** `Dpop::JtiReplayGuard` writes through
  `DpopProofStateable` to Client and Operator proof-state tables with a 300-second TTL on
  `expires_at`. Historical Visitor rows are outside current route ownership. Expired rows are pruned
  by `DpopProofStatePurgeJob` (see Retention below).
- **This conforms to RFC 9449** where JTI checking is SHOULD, not MUST.
- **Supported algorithms:** ES256 and ES384 only (no RSA).
- **Adoption posture:** DPoP remains supported and maintained as optional proof-of-possession
  infrastructure. New product flows should not adopt it by default; before a flow depends on DPoP,
  review this implementation, the current OAuth/OIDC boundary, client key storage, nonce handling,
  and replay behavior.

## Implementation

Server-side DPoP support lives in flat `dpop_*.rb` files under `app/lib/` and `app/services/`:

| File                                            | Purpose                                            |
| ----------------------------------------------- | -------------------------------------------------- |
| `app/lib/dpop_proof_verifier.rb`                | DPoP proof JWT validation (RFC 9449 Section 4.3)   |
| `app/services/dpop_request_verifier.rb`         | Per-request DPoP verification orchestrator         |
| `app/services/dpop_jti_replay_guard.rb`         | RDB-backed JTI deduplication (stateful paths only) |
| `lib/jit_security_jwt_thumbprint_calculator.rb` | RFC 7638 JWK Thumbprint and `ath` computation      |

Visa's APP and ORG OAuth token controllers forward the `DPoP` proof header, request URI, and request
method to the token exchange coordinator. When validation succeeds, the issued access token and
persisted token row are both bound with `dpop_jkt`.

Visa token exchange grants that allow an optional `DPoP` proof header store a valid proof key
thumbprint on the token row and embed the same value in the issued JWT `cnf.jkt` claim. The FAPI 2.0
authorization-code flow always requires a valid DPoP proof at `/oauth/token`. PAR may omit
`dpop_jkt`; when supplied, the PAR thumbprint pins redemption to that key, and when omitted, the
proof used for code redemption supplies the key bound to the issued access token. A DPoP proof
supplied at PAR is verified and persisted as the binding even when `dpop_jkt` is omitted.

Resource enforcement runs through `Authentication::CurrentResourceResolver` for Authorization-header
access. A token with `cnf.jkt` must be presented as `Authorization: DPoP <token>` with a matching
proof header. Presenting a DPoP-bound token as Bearer, omitting the proof, or sending a proof whose
`ath` does not match the access token fails authentication and returns a fresh `DPoP-Nonce` header
where the authentication pipeline can set one.

Client and Operator token records store:

- `dpop_jkt` (string) — Base64url-encoded SHA-256 thumbprint of the client's public key

JWT access tokens include:

- `cnf.jkt` claim — the same thumbprint, embedded in the token for binding verification

## Proof Validation Steps

1. JWT header: `typ == "dpop+jwt"`, `alg` in {ES256, ES384}, `jwk` present (public key only)
2. Verify signature using the embedded `jwk`
3. `htm` matches HTTP method
4. `htu` matches HTTP URI (scheme + authority + path)
5. `iat` within acceptable time window
6. If access token provided: `ath == Base64url(SHA256(access_token))`
7. `cnf.jkt` in the access token matches the thumbprint of the proof's `jwk`

## Retention

JTI replay rows and issued nonces are short-lived. Each row carries `expires_at`
(`DpopProofStateable::TTL_SECONDS`, 300s). `DpopProofStatePurgeJob` deletes expired rows from the
Client and Operator proof-state tables in batches. It is scheduled from `config/recurring.yml`
(`dpop_proof_state_purge`). These tables are **not** covered by `RetentionPurgeJob`, which is keyed
on `purge_eligible_at`, not `expires_at`.

## Current Adoption Posture

The current Visa APP/ORG token endpoints keep DPoP available as an optional sender constraint for
registered external clients. Existing server-side interfaces, token claims, persisted `dpop_jkt`
fields, Client and Operator proof-state tables, nonce/JTI services, cleanup jobs, and verification
coverage remain. DPoP does not add local RP or product API routes to Access.

DPoP support being enabled does not by itself approve an external client to use it. A registered
client that relies on DPoP must follow the Visa OIDC contract and its reviewed key-storage and
replay requirements.

## Relationship to DBSC

DPoP and DBSC (W3C Device Bound Session Credentials) serve similar purposes but target different
flows:

| Mechanism | Flow                                | Binding target                     |
| --------- | ----------------------------------- | ---------------------------------- |
| DBSC      | Browser cookie-based sessions       | Session cookie bound to device key |
| DPoP      | API access via Authorization header | Access token bound to client key   |

DBSC is the active browser-session binding mechanism. DPoP remains available for
Authorization-header token binding where an explicitly reviewed native or API flow chooses it. The
retired Palm bearer API is not a current DPoP consumer.

## External Client Use

Visa issues OIDC tokens to registered relying parties. The RP's application owns its callback,
browser session and resource API. A client may use DPoP-bound access tokens when its registration
and supported resource calls require sender constraint; Access does not serve the RP's API surface.
`device_id` is a device identifier, not proof of possession. DBSC binds browser cookies to a device
key pair, while DPoP binds an access token to a client key pair.

### Refresh Token Rotation Family

The primary defense against refresh token theft is **rotation family management** (RFC 6749 Section
10.4):

- Each refresh token use issues a new refresh token and invalidates the previous one.
- All tokens in a family share a `token_family` identifier.
- If a previously invalidated refresh token is presented (replay), the server revokes the entire
  family and forces step-up authentication.
- This detects token theft regardless of client type or transport mechanism.

Rotation family management is the core security invariant. DBSC and DPoP add defense-in-depth but
are not substitutes for rotation.

### Native App DPoP Readiness

Native apps (iOS / Android) do not require DPoP at this time. However, the server-side
infrastructure is designed to accept DPoP proofs from native clients that receive Authorization-
header access tokens:

- Client and Operator token records already store `dpop_jkt`.
- `DPoP::ProofValidator` and `DPoP::RequestVerifier` are client-agnostic.
- The `cnf.jkt` claim in JWT access tokens works regardless of client type.

The current policy is **maintained optional DPoP** for native clients:

- If a native client sends a DPoP proof header, the server validates it and enforces binding.
- If no DPoP proof is present, the server accepts the token as a standard Bearer token.

Before native apps adopt DPoP, review the current DPoP implementation and threat model. If adopted,
the private key should be stored in platform secure hardware (iOS Secure Enclave / Android
Keystore). This prevents token exfiltration from being exploitable even if the access token itself
is leaked.

DPoP enforcement for native clients can be made mandatory in a future phase without server-side
changes.

## Related

- `docs/architecture/dbsc.md` — DBSC specification and implementation
- GitHub #573 — Original DPoP plan
- GitHub #731 — DPoP server-side implementation (DB + model + service)
- GitHub #732 — DPoP web-side design proposal (Next.js proof generation)
- GitHub #733 — OIDC standard endpoints
