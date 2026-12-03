# Prepare Visa App OIDF Conformance Test Environment

Status: development environment used on 2026-11-25 and 2026-11-27. Enough to finish the FAPI 2.0
Security Profile Final plan against `https://visa.umaxica.app`. Production-key confirmation, the
token-endpoint rate limit, and credential retirement before publication remain.

## Reconciliation (2026-12-03)

Evidence: [2026-11-25](../../evidence/2026-11-25-oidf-conformance-run-K7Q2.md),
[2026-11-27](../../evidence/2026-11-27-oidf-fapi2-happy-flow-P7K3.md).

| Gap from 2026-11-24                                         | Class                        | Current fact                                                                                                                                                                |
| ----------------------------------------------------------- | ---------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Official suite session and alias                            | Done for the development run | The owner signed in. Plan `5o1eJAUG8qbaV` (alias `umaxica-visa-app`) ran to completion.                                                                                     |
| Two confidential clients, public PS256 keys, both callbacks | Done in development          | `oidf-conformance-1` and `oidf-conformance-2` are registered. Client 2 uses the callback with `dummy1` and `dummy2`. PAR for client 2 returned 201 after that registration. |
| Disposable test user                                        | Done for the development run | The owner completed Google sign-in for each browser step. Retire that account and any disclosed suite keys before results are published.                                    |
| Suite egress and the 10 requests/minute token limit         | Owner decision               | Module #42 returned 429 until the run waited. The limit stayed in place. Whether a busy RP needs a different limit is still open.                                           |
| Deployed revision and live JWKS `kid`                       | Manual before submission     | The runs used the development server and `kid` `development-visa-app-ps256-a`. A production release and production key must be recorded before submission.                  |

## Goal

Provide the suite access, client registrations, public keys, test user, and network/rate-limit
readiness required to run the official OpenID Foundation conformance plans against Visa App without
weakening production security boundaries.

## Gaps identified on 2026-11-24

- **Official suite access**: No authenticated browser session for
  `https://www.certification.openid.net/` was available (plan API returned HTTP 401 without login).
- **Suite client registration and public-key-only verification**:
  `OidcClientStoresStaticClientStore` (`app/values/oidc_client_stores_static_client_store.rb:18-81`)
  only registers the nine hardcoded first-party RPs. FAPI 2.0 requires two distinct confidential
  clients with separate `PS256` keys and exact suite callbacks:
  - `https://www.certification.openid.net/test/a/<ALIAS>/callback`
  - `https://www.certification.openid.net/test/a/<ALIAS>/callback?dummy1=lorem&dummy2=ipsum` In
    addition, `OidcClientRegistry.validate_private_key_jwt_configuration!`
    (`app/values/oidc_client_registry.rb:143-165`) checks for a local **private** key for every
    registered `private_key_jwt` client, whereas external suite clients must only register public
    keys in Visa.
- **Dedicated disposable test user**: Not yet provisioned or documented for
  `https://visa.umaxica.app`.
- **Network reachability and `/oauth/token` IP rate limit**: The official suite sends backend
  requests from fixed egress IP `35.196.44.185`. `Visa::App::Oauth::TokensController`
  (`app/controllers/visa/app/oauth/tokens_controller.rb:24-35`) enforces `10` requests per minute
  per IP (`token_exchange_ip`), which is likely to return HTTP 429 during back-to-back FAPI 2.0
  modules (especially with `use_dpop_nonce` retries and negative test loops).
- **Deployed revision and live JWKS keyset**: Confirm that the deployed `https://visa.umaxica.app`
  release includes the working-tree fixes for historical findings A1, A2, A3 (rotation), A4, A7, and
  A8. Live `/.well-known/jwks.json` currently serves `kid: "development-visa-app-ps256-a"`; confirm
  the keyset and environment naming boundary before certification submission.

## Work

- Establish an authenticated session on `https://www.certification.openid.net/` and select a unique
  `ALIAS`.
- Define a scoped, revocable registration mechanism for the two FAPI 2.0 test clients with
  public-key-only `private_key_jwt` verification and the two required callback URIs.
- Provision a dedicated disposable App test user and document its retirement checklist prior to
  publishing certification logs.
- Verify Cloudflare / Tunnel reachability from `35.196.44.185` and establish a safe rate-limit plan
  for `/oauth/token` during suite execution without exposing production to abuse.
- Verify the deployed Access revision and live signing keyset (`kid`).

## Done when

- Both suite clients, their public PS256 keys, their callbacks, and the disposable test user are
  ready and documented for retirement after certification.
- The official suite can reach Discovery, JWKS, PAR, Authorize, Token, and UserInfo endpoints
  without false 403/429 blocks.
- The tested Access release and live JWKS `kid` are recorded.

Related: [Visa App certification plan](2026-11-24-visa-app-certification-plan.md) ·
[FAPI 2.0 Security Profile Final](2026-11-24-visa-app-fapi-2-security-profile-final.md)
