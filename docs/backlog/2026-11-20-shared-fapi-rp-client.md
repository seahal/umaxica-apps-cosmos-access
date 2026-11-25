# Shared FAPI RP Client Before the Number of RPs Grows (2026-11-20)

Owner: Access (Visa as OP) with every first-party RP repository. Status: open, not started. Related:
[`plans/2026-11-20-fapi-oidc-conformance-gap-review.md`](../../plans/2026-11-20-fapi-oidc-conformance-gap-review.md)
(A1, A8, G1-G3, sender-constraint decisions).

## Problem

The owner expects many more first-party RPs (Edit, Palm, Warp, Core and others). FAPI 2.0 is
required and sender constraint uses DPoP (owner, 2026-11-20). DPoP work does not grow at Visa: one
PAR endpoint and one token endpoint verify every RP the same way; only replay records (`jti`) and
traffic grow. It grows at every RP server, which must:

- hold and rotate a DPoP key and a `private_key_jwt` key;
- sign a `dpop+jwt` proof per request and retry once with the nonce on `use_dpop_nonce`;
- register `dpop_jkt` at PAR and use PKCE S256, `state`, `nonce` and the `iss` check;
- read endpoints from Visa's discovery document (G1).

State at 2026-11-20:

- Governance (Base) has the only complete implementation, `app/adapters/base_fapi_visa_client.rb`,
  used for PAR and code exchange (no refresh: G2).
- Press and Sphere have a separate, older RP implementation
  (`app/controllers/concerns/oidc_callback.rb`, Sphere `app/operations/rp_refresh_committer.rb`)
  with no DPoP. It works only with Bearer tokens and stops working at Visa once A8 makes DPoP
  mandatory.
- Copying the Base client into each new RP would repeat the drift seen in the Auth screens, where
  per-screen copies replaced shared parts.

Palm is a browser-based first-party RP: DPoP lives on Palm's server; the iOS and Android apps keep
browser front-channel sign-in with cookies and DBSC.

## Intended shape

- One shared RP client used by every first-party RP (a gem or shared library), with Base's
  `BaseFapiVisaClient` as the starting reference: discovery-driven endpoints, PAR, PKCE, DPoP with
  nonce retry, `private_key_jwt`, `iss`/`state`/`nonce` checks, ID Token verification, and refresh
  once G2 is resolved.
- A written key-management procedure per RP: where the DPoP and client-assertion keys live
  (credentials or KMS), how they rotate, and how Visa's client registration (JWKS) is updated.
- Press and Sphere move to the shared client before they are connected to Visa again.
- New RPs (Edit, Palm, Warp, Core, ...) adopt the shared client from the start; no per-RP copies.

## Principle: Visa tokens stay on the RP server (owner, 2026-11-20)

Access, refresh and ID tokens that Visa issues to an RP stay inside that RP's server. They are not
sent to the browser (no cookie carrying a Visa token) and not handed to native apps. The browser and
apps receive only the RP's own session credential, bound to the device (DBSC in browsers; a
device-held key such as Secure Enclave or Android Keystore in apps, chosen when Palm's design
settles). Reason: an RP that keeps Visa tokens in browser cookies acts as a proxy for a stolen
cookie, so client authentication and DPoP no longer protect the refresh token, and the decision not
to rotate OAuth refresh tokens (A3) would leave a stolen refresh cookie usable until expiry.

State at 2026-11-20: Governance (Base) already follows this. Sphere (Palm and the other cells using
`app/controllers/concerns/oidc_callback.rb` `store_oidc_rp_credentials!`) puts the Visa access and
refresh tokens into httponly cookies (`OidcRpCookieName.access`, `.refresh`) and verifies the access
JWT per request (`app/services/rp_request_authenticator.rb`); it must change to the server-side form
when it moves to the shared client. Press uses the same older RP code and is checked at that time.

Palm (owner, 2026-11-20): sign-up, sign-in and sign-out always go through the browser and Visa; the
Rails server and the browser establish the credential; the iOS/Android app then takes over through
Palm's own credential. The app never talks to Visa; anything that needs Visa goes through the
browser again. The Palm-to-app channel is Palm's own API and outside FAPI.

## Order

1. Fix the conformance blockers that shape the client contract (A1 custom `typ`, G1 discovery, G2
   refresh, A8 DPoP mandatory).
2. Extract the shared client from Base and switch Base to it.
3. Move Press and Sphere (server-side token storage per the principle above); then onboard new RPs
   on it.
