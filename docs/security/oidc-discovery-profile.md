# OIDC Discovery Profile

> **Current scope (2026-11-10):** Visa APP and ORG are the local OpenID Provider and Authorization
> Server surfaces. Auth APP and ORG provide credential ceremonies. External relying-party client
> registrations remain in Visa, but their callbacks, sessions, and browser routes belong to their
> own repositories. Do not infer local RP routes from a registered OIDC client.

Visa (`https://visa.umaxica.app` and `https://visa.umaxica.org`) is the only local IdP /
Authorization Server. External registered clients hold no IdP authority. This document records the
intentional, non-default choices in Visa's published OIDC metadata so reviewers do not mistake them
for gaps. Older Acme vocabulary in cited decisions is retained as protocol history.

Source of truth: `app/values/oidc_discovery_document.rb`, `app/values/oidc_issuer.rb`, and
`app/values/oidc_client_registry.rb`.

Discovery advertises `response_types_supported: ["code"]` and
`code_challenge_methods_supported: ["S256"]`. There is no registration-scoped
`response_type=id_token` exception. The Base App sign-in slice uses authenticated PAR, authorization
code, PKCE S256, `private_key_jwt`, and DPoP. Code redemption is enabled per client only when the
registry classifies that client as PAR-eligible for the expected realm; it is not a Base-only switch.
The transaction scope must contain `openid` and stay within that client's allowed scopes. A
`client_id` may be omitted when `private_key_jwt` is used; in that case the assertion's `sub` is
only a candidate lookup key until the registered key verifies the assertion. If form `client_id` is
present, it must match the verified assertion identity. App and Org realm mismatches are rejected
before assertion `jti` consumption. The global response-type metadata describes the Visa surface
and does not grant every client permission to use every endpoint or grant.

## ID Token algorithms and PS256-only client assertions

`id_token_signing_alg_values_supported` and `token_endpoint_auth_signing_alg_values_supported` are
managed separately. Visa ID Tokens advertise `["RS256", "PS256"]` only when an active RS256 signing
key is configured for that realm; otherwise they advertise `["PS256"]`. Token endpoint client
assertions continue to accept and advertise only `["PS256"]`.

Auth access JWTs follow RFC 9068 in token structure, claims, semantics, and validation requirements.
PS256 is the sole supported access-token signing algorithm, using RSA keys of at least 3072 bits.
UMAXICA intentionally does not implement the RFC 9068 §2.1 requirement that conforming authorization
servers and resource servers include RS256 among their supported access-token signature algorithms.
PS256 itself is permitted by RFC 9068; the deviation is the absence of RS256 support for access
tokens. Preference JWTs use a separate realm shape and keyring; see
`adr/preference-realm-jwt-and-host-bound-browser-binding.md` and `adr/rfc9068-access-token-profile.md`.

The Visa OIDC signing policy is:

- All nine first-party RP registrations explicitly request PS256 ID Tokens. An external registered
  client that omits `id_token_signed_response_alg` uses RS256; unsupported values are rejected.
- Access signs ID Tokens and Back-Channel Logout Tokens using that client's registered algorithm.
  The App and Org realms have separate optional RS256 key records. There is no fallback from a
  missing or invalid RS256 key to PS256. PS256 and RS256 records must not reuse the same RSA public
  key material, even if they use different `kid` values.
- Visa publishes the PS256 surface keys and, when configured, the corresponding RS256 ID/Logout
  Token keys at the same realm JWKS URI. Auth surface and RP client key collections remain PS256.
- Access accepts only PS256 client assertions and requires RSA keys with moduli of at least 3072
  bits. Governance, Sphere and Press now sign PS256 assertions; their signing implementations and
  key material remain with the respective RP owners.
- Client assertions for the FAPI profile use the configured Visa issuer identifier as `aud`; the
  token endpoint URL is not the assertion audience.

The logout completion URI is not part of discovery. Discovery publishes `end_session_endpoint` on
the matching Visa APP or ORG host. Any registered RP completion URI is validated against that
client's Visa registration and served by the external RP owner. FAPI clients continue to request
PS256; optional RS256 support for base OIDC clients does not make an RS256 client FAPI-conformant.

Access tokens, DPoP proofs, client assertions, ceremony tokens and Jump tokens continue to use PS256.
ID Tokens and Back-Channel Logout Tokens use the client's explicitly registered or defaulted
algorithm. The Edge Jump receiver's published contract still specifies ES384; Jump must migrate
before live return tokens interoperate with this Access cut-over. Live verification is currently
unavailable while the deployed Jump JWKS returns 503.

RS256 client assertions and RS256 signing for token families other than Visa OIDC ID/Logout Tokens
remain unsupported.

## `ri` is not part of the OIDC contract

`ri` (region identifier, `jp` / `us`; see `app/services/request_context_contract.rb`) is a
localization/preference hint, not an OIDC protocol parameter.

- The discovery endpoint is served by a `BareController` and ignores `ri`.
- `issuer` is always the corresponding APP or ORG Visa origin with no query or fragment, regardless
  of `ri`.
- Advertised endpoints (`authorization_endpoint`, `token_endpoint`, `userinfo_endpoint`, `jwks_uri`,
  `revocation_endpoint`, `end_session_endpoint`) never contain `ri`.
- Key selection is by surface (host), orthogonal to `ri`; Visa ID/Logout Token keys additionally
  select the algorithm-specific issuer record within that realm.

A client may pass `?ri=jp` on requests for UI localization, but the OIDC contract (issuer, endpoint
URLs, key selection) does not depend on it and must never be broken by it.

## UserInfo is a bearer resource

`/oauth/userinfo` authenticates with an OAuth **access token** only:

- No cookie/session fallback.
- ID tokens are not accepted as bearer credentials.
- `openid` scope is required; missing scope yields `403` with
  `WWW-Authenticate: Bearer error="insufficient_scope", scope="openid"`.
- Missing/invalid tokens yield `401` with `WWW-Authenticate: Bearer ...` (RFC 6750 §3).
- Profile claims are scope-gated: `email` / `email_verified` require the `email` scope, `name`
  requires the `profile` scope.

## Signing-key hygiene on public deployments

`JitSecurityJwtRegistry` refuses to publish dev/test/fixture-marked `kid`s outside local Rails
environments (`enforce_public_key_hygiene?`). Development and test may mint local keys; production,
staging, review, and other non-local environments must provide deployable key identifiers. See
`docs/runbooks/jwt-key-rotation.md` for rotation guidance.

## Delivered reconciliation (2026-10-24)

Visa is the active APP/ORG OIDC discovery, authorization, token, UserInfo and logout authority. The
discovery document is generated from the retained client registry and advertises only supported
grant types and endpoints. UserInfo accepts Bearer credentials on GET or POST and applies
scope-filtered claims. External RP return destinations remain registered protocol data, not local
Access routes.
