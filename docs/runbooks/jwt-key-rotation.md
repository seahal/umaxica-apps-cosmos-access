# JWT Key Rotation

> **Current scope (2026-11-10):** This runbook covers keys used by the local Auth APP/ORG and Visa
> APP/ORG surfaces, including Visa's OpenID Provider keys. Auth does not issue general login
> sessions or OP authority. External relying parties own their private signing/state keys and local
> sessions; rotate those in the owning repository. Their Visa client registrations remain intact.

## Scope

This runbook covers retained Auth tokens, APP/ORG Preference tokens, Visa OIDC ID Tokens, and the
local JWKS keyrings. Jump RT has additional redirect-specific steps in
`docs/runbooks/jump-rt-key-rotation.md`.

## Runtime Model

`Jit::Security::Jwt::Registry` is the source of truth built at boot. Request handlers must not parse
keyset JSON, read credentials, read files, call KMS, or make network calls for local signing or JWKS
rendering.

Responsibility boundaries:

- `Jit::Security::Jwt` is the low-level JWT/JWK/JWKS/key registry layer.
- `Security::TokenLifetimes` owns application token-family TTL and old-kid verification windows.
- `Security::Jwt::*Codec` classes own token-family encode/decode details for Auth access tokens,
  Preference JWTs, OIDC ID Tokens, and JumpRT.
- Controllers and concerns should call the existing services/facades; they should not read key
  material or construct JWKS documents.

Current private keys are loaded once. Current public JWKs are derived once from those private keys.
Legacy public keys are loaded as grace keys. Revoked kids are rejected even when stale public JWKS
documents still contain them.

The registry validates the same invariants in every environment. Non-empty issuer records require an
issuer, audience, active kid, active private key, valid public JWK fields, and an active key that is
present in JWKS. Optional surface records with no active kid and no keys may remain empty.

`*_PUBLIC_KEYSET` must be public JWK Set JSON:

```json
{
  "keys": [
    {
      "kty": "RSA",
      "kid": "...",
      "alg": "PS256",
      "use": "sig",
      "n": "...",
      "e": "AQAB"
    }
  ]
}
```

Do not store private DER, private PEM, or private JWK fields in public keysets.

## Required Key Names

Auth:

```text
AUTH_JWT_ACTIVE_KID
AUTH_JWT_PRIVATE_KEYSET
AUTH_JWT_PUBLIC_KEYSET
AUTH_JWT_REVOKED_KIDS
AUTH_JWT_ISSUER
AUTH_JWT_CLIENT_AUDIENCES
AUTH_JWT_OPERATOR_AUDIENCES
AUTH_JWT_CLIENT_CLIENT_ID
AUTH_JWT_OPERATOR_CLIENT_ID
```

Both auth audience variables are required and must contain non-empty, comma-separated values.
Audience values must not overlap across client and operator resource types; missing, blank, or
overlapping configuration fails closed. In production, issuers and audiences containing a
development/test marker, a loopback host, or the `.test` TLD are rejected at boot. The clock-skew
leeway is fixed at 30 seconds; there is no leeway environment variable.

Auth access, OIDC ID, and separated-RP OP token verification pass the fixed allowance explicitly to
the `iat` verifier (`verify_iat: { leeway: 30 }`); the gem's general `leeway` covers `exp` and `nbf`
only. Preference JWTs allow that same fixed 30 seconds for `iat` while checking expiration without
extra leeway. OIDC client assertions also allow 30 seconds for `iat` while retaining their
additional strict expiration check. `verify_expiration` and `verify_not_before` are the supported
gem option names. The explicit expired-access decoder exempts only `exp` for logout/revocation
identification and retains signature and other claim checks.

Apple's upstream signature algorithm behavior and the separate Rails `secret_key_base` compromise
response are recorded in
[JWT validation and key risk decisions](../../adr/jwt-validation-and-key-risk-decisions.md).

Preference:

```text
PREFERENCE_APP_JWT_ACTIVE_KID
PREFERENCE_APP_JWT_PRIVATE_KEYSET
PREFERENCE_APP_JWT_PUBLIC_KEYSET
PREFERENCE_APP_JWT_REVOKED_KIDS

PREFERENCE_ORG_JWT_ACTIVE_KID
PREFERENCE_ORG_JWT_PRIVATE_KEYSET
PREFERENCE_ORG_JWT_PUBLIC_KEYSET
PREFERENCE_ORG_JWT_REVOKED_KIDS
```

APP and ORG issuer origins and audiences are fixed in the registry. These two realm keyrings are
independent; there is no generic Preference issuer, client ID, or shared audience list. Their exact
token contract is defined in `adr/preference-realm-jwt-and-host-bound-browser-binding.md`. Retired
COM preference configuration is not part of current deployment requirements; retained COM models and
database history are covered by the separate model/database report.

Visa OP issuer-surface JWKS:

```text
JWT_<NAMESPACE>_ACTIVE_KID
JWT_<NAMESPACE>_PRIVATE_KEY
JWT_<NAMESPACE>_PUBLIC_KEYSET
JWT_<NAMESPACE>_REVOKED_KIDS
```

The currently registered Access issuer namespaces are `AUTH_APP`, `AUTH_ORG`, `VISA_APP`, and
`VISA_ORG`. Their private keys use the names above. Access's local RP assertion and signed-state
keys use `OIDC_CLIENT_<NAMESPACE>_ACTIVE_KID` and `OIDC_CLIENT_<NAMESPACE>_PRIVATE_KEY`; those
private values must also be RSA 3072-bit or larger PKCS#8. External RP assertion verification keys
remain in the corresponding public keyset and must use PS256 with RSA moduli of at least 3072 bits.
Access refuses ES384 and other algorithms for client assertions. Governance, Sphere and Press sign
PS256; each RP owner is responsible for its own private key and published public JWKS.

Production should source private material from the production secret backend. Rails credentials are
acceptable for development and test. Only currently deployed Visa APP/ORG and Auth APP/ORG
namespaces are in local rotation scope; external RP key material remains with each RP owner.

## Rotation Procedure (maintenance window)

Owner decision (2026-11-20): Visa/Auth signing-key rotation runs inside a planned maintenance
window. Announce a 90-minute window, keep the actual stop to 60 minutes, and finish the work in
about 45 minutes so the remaining time is buffer. The window replaces the 1 h 5 min publication wait
of D-144: the wait existed only because RPs could still hold a JWKS without the new key while it was
already signing. During the window nothing is issued or verified, every first-party RP is restarted
(their JWKS caches, such as Governance's `OidcOpJwksClient`, live in process memory), and CDN caches
are purged, so no RP can start with a stale JWKS.

Preconditions (before the window):

- Every first-party RP that verifies Visa/Auth tokens is listed and its owner is available to stop
  and restart it inside the window. A third-party RP that cannot be restarted needs the
  pre-publication path below instead.
- Generate the new key in advance: RSA 3072-bit or larger, PKCS#8, globally unique `kid` (for
  example `visa-app-ps256-prod-2026-11-a`), stored in the secret backend as a new, not yet active
  version. This moves the slowest step out of the window.
- Prepare the configuration change (`ACTIVE_KID`, private key, public keyset) and the release.

Inside the window (target times from the stop):

1. T+0: Put Access and every first-party RP into maintenance. Stop issuing and accepting tokens.
2. T+5: Apply the prepared configuration in one deployment: new `ACTIVE_KID`, its private key, and a
   public keyset that contains the new public JWK. Keep the old public JWK only for token families
   whose lifetime outlasts the window (see the table below).
3. T+15: Confirm boot validation passes and `/.well-known/jwks.json` serves the new `kid`.
4. T+20: Purge CDN caches for the JWKS and discovery documents of every rotated namespace.
5. T+25: Restart every first-party RP so no process keeps an old JWKS.
6. T+30: Verify: a sign-in through Base and through `umaxica-apps-mock-oidc` (`openid-client`)
   succeeds, new ID Tokens and access tokens carry the new `kid`, and a token signed with the old
   `kid` is refused where its family no longer keeps the old key.
7. T+45: Record the old and new `kid`, the deployment revision and the verification time in the
   release evidence. Keep the time until T+60 as buffer.
8. T+60: Lift maintenance on Access and the RPs.

Old public keys after the window:

| Token family              | Lifetime                                            | Old public key after the window                                                  |
| ------------------------- | --------------------------------------------------- | -------------------------------------------------------------------------------- |
| Visa OIDC ID Token        | 5 min (`OIDC_ID_TOKEN_TTL`)                         | Remove: every token expired during the stop                                      |
| Visa OAuth access JWT     | 5 min (`OIDC_ACCESS_JWT_TTL`) + 30 s                | Remove                                                                           |
| Back-Channel Logout Token | 2 min (`OpLogoutTokenIssuer::LIFETIME`)             | Remove                                                                           |
| Auth access JWT           | 5 min (`AUTH_ACCESS_JWT_TTL`)                       | Remove                                                                           |
| Browser access JWT        | 10 min (`BROWSER_ACCESS_JWT_TTL`)                   | Remove                                                                           |
| JumpRT                    | 30 s (`JUMP_RT_TTL`); see `jump-rt-key-rotation.md` | Remove                                                                           |
| Preference JWT            | 400 days                                            | Keep until `ANONYMOUS_REALM_TOKEN_TTL + JWKS_ROTATION_LEEWAY + CDN_STALE_LEEWAY` |

Refresh tokens and browser sessions are opaque database records, not JWTs, so users stay signed in
across the window. Never delete an old key solely because the active signer changed.

External RP OIDC `state` keys stay with each RP owner: keep the old public key verifiable for at
least 30 minutes plus `CLOCK_SKEW_LEEWAY_SECONDS` (`adr/rp-oidc-state-and-return-target.md`, D-150).
Access reads RP public keys from its configuration, so an RP key change needs an Access deployment;
schedule it in the same window.

Pre-publication path (only when an RP cannot be restarted in the window): publish the new public JWK
at least `CACHE_TTL + MAX_STALE_TTL` (1 h 5 min, D-144) before the window, confirm a successful
Discovery/JWKS read from that RP, and only then switch `ACTIVE_KID` inside the window.

Old verification keys should be public JWKs only. Do not keep old private keys in production runtime
unless rollback still requires the previous signer.

Conformance testing note: Access accepts client-assertion keys of RSA 3072 bits or larger, stricter
than FAPI's 2048-bit minimum. When configuring the OpenID conformance suite, supply your own client
JWKs of at least 3072 bits instead of 2048-bit test keys.

## Emergency Revocation

A compromised key is replaced in an immediate maintenance stop, because a revoked-kid setting in
Access cannot make an RP discard a JWKS it has already cached (RPs cache up to 1 h 5 min).

1. Put Access and every first-party RP into maintenance at once.
2. Add the compromised `kid` to the relevant `*_REVOKED_KIDS`, install a new private key and
   `ACTIVE_KID`, and remove the compromised public key from the public JWKS, in one deployment.
3. Purge CDN JWKS and discovery caches.
4. Restart every first-party RP so their in-memory JWKS caches are empty.
5. Confirm the compromised `kid` is rejected by Access and by each RP, then lift maintenance.

## Rollback

Keep old private key secret versions until rollback is closed. To roll back, restore the old
`ACTIVE_KID`, restore/select the matching private-key secret version, keep both public JWKs in JWKS
until both token populations expire, then deploy.
