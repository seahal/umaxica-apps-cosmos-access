# Visa and Auth support for Base step-up

Status: accepted (owner, 2026-11-20). Author: Claude Code. Codex implements; Claude Code does not
implement this change. Base App and Base Org are delivered together.

## Relationship to existing records

- Counterpart of Governance spec
  `umaxica-apps-cosmos-governance/specs/base-fapi-step-up/spec.md` (accepted 2026-11-20), which
  defines the RP side. Both specs must ship together for step-up to work end to end.
- Successor of this repository's [OP-mediated step-up](../op-mediated-step-up/spec.md) for Base App
  and Base Org on the FAPI profile. Its criteria apply except where this spec replaces them; in
  particular refresh rotation at step-up (its AC-7, AC-14) is withdrawn.
- Follows the Base FAPI sign-in profile ([Base App FAPI login](../base-app-fapi-login/)): PAR with
  `private_key_jwt`, DPoP-bound code exchange, PKCE S256.

## Owner decisions (2026-11-20)

- Step-up conforms to the published standards: RFC 9470 for the RP challenge; OpenID Connect Core
  1.0 re-authentication (`prompt=login`, essential `acr` and `auth_time` through `claims`) answered
  by a new ID Token; FAPI 2.0 Security Profile, so the request arrives through PAR.
- The class is `https://visa.umaxica.app/acr/reauthentication`, compared byte for byte.
- Visa accepts the step-up `claims` on PAR for `base-app-ww` and `base-org-ww`.
- Single purpose: step-up only proves a fresh re-authentication. It creates no new OP session, root
  token, device session or grant, and issues or rotates no refresh token.
- Cancellation at Auth returns to the RP's registered step-up callback as an OIDC error response
  (`error=access_denied` with `state`), so the RP can send the user back to the original page.
- Acceptable methods are decided on both sides: Governance by operation and Security Mode, Access by
  enforcing the owner's Security Mode during the ceremony.
- The RP reuses the result for 300 seconds after `auth_time` (RP-side rule; Access only reports
  `auth_time`).

## Observed current state (`ab27388e6`, read-only)

- `OidcPushedAuthorizationRequestCoordinator::ALLOWED_PARAMETERS` has no `claims` or `acr_values`
  (`app/services/oidc_pushed_authorization_request_coordinator.rb:27-30`); the pushed request row
  stores no step-up flag (`persist_pending_request!`).
- `OidcAuthorizeRequestResolver` already parses the canonical step-up `claims` and returns
  `step_up_requested` (`app/resolvers/oidc_authorize_request_resolver.rb:42-52,180-208`).
- Direct authorization with a step-up request raises `unmet_authentication_requirements`
  (`app/controllers/concerns/oidc_authorization_start.rb:18-21`).
- Every Auth step-up route of both realms points to `UnavailableCeremoniesController`
  (`config/routes/auth.rb:181-190,328-337`).
- The authorization result finalizer establishes a root token and refresh token
  (`app/services/visa/app/oidc_authorization_result_finalizer.rb:228-233`), and code redemption
  always issues a refresh token (`app/services/oidc_authorization_code_redemption_service.rb:206-216`).
  Both are sign-in behavior.
- The step-up callback `/verification/oidc/callback` is registered for both clients
  (`app/values/auth_boundary_authority_map.rb:79`, `app/values/oidc_client_stores_static_client_store.rb:71`).

## Scope

In scope, for both realms (`app`: client, `org`: operator):

1. PAR accepts the canonical step-up request and persists it.
2. Visa authorization with a step-up PAR request requires a live OP session of the same client and
   subject, and starts an Auth step-up ceremony instead of sign-in.
3. Auth runs the step-up ceremony with the methods allowed by the owner's Security Mode, passkeys at
   the Auth FQDN.
4. Visa completes the step-up: an authorization code bound to the step-up, then an ID Token with the
   class, the re-authentication `auth_time` and `amr`, and the existing `sid`.
5. Cancellation and failures return to the RP callback as OIDC error responses.
6. Durable audit of request, success, cancellation and refusal.

Out of scope: other clients, Tech, sign-in and sign-up changes, bootstrap and credential
registration, Discovery changes beyond the two clients, production operations.

## Requirements

- R-1 PAR input: `claims` is accepted for `base-app-ww` and `base-org-ww`. The only accepted value
  is the canonical claims request (essential `acr` with the class, essential `auth_time`, in
  `id_token`), validated by `OidcAuthorizeRequestResolver`. `acr_values`, if present, must equal the
  class. A step-up request must carry `prompt=login`; without it, or with any other prompt, PAR
  answers `invalid_request`. Malformed `claims` is `invalid_request`; an unsupported class is
  `invalid_request` at PAR. `toggle_ref` is refused with a step-up request. The step-up PAR client assertion
  includes `step_up_sub` and `step_up_grant`, the RP's expected subject and grant identifier.
  Ordinary authorization requests reject these assertion claims.
- R-1a Step-up request storage (revised 2026-11-20): the shared pushed request tables keep their
  current shape. Each realm gets a step-up request table linked one-to-one to its pushed request
  (all columns NOT NULL, unique on the pushed request), holding a digest of the canonical claims and signed subject and grant expectations, the
  class and the creation and expiry times. PAR writes the pushed request and the step-up row in one
  transaction. Purpose is decided at consumption by the registered `redirect_uri`, not by `prompt`:
  a request to the client's step-up callback must have a step-up row, and a request to the sign-in
  callback must not. A mismatch in either direction is refused as `invalid_request`; it never falls
  back to sign-in or sign-up. Consuming the pushed request and its step-up row happens in the same
  transaction. No backfill, default or deploy-time drain is needed.
- R-2 Authorization: consuming a `step_up` pushed request requires the browser's live OP session for
  the same client and realm, whose subject and `sid` are fixed into the authorization transaction.
  Visa compares the live grant's subject with the authenticated PAR expectation before creating
  the authorization transaction or handing off to Auth.
  Without such a session, Visa redirects to the RP callback with `error=login_required`. A step-up
  transaction never switches to sign-up, never offers session selection and never creates or
  replaces an OP session, root token or device session.
- R-3 Ceremony: Visa admits the transaction to Auth with purpose `step_up`. Auth replaces the
  `UnavailableCeremoniesController` mappings of `/verification` with the step-up ceremony for both
  realms. Acceptable methods come from one table keyed by realm and the owner's Security Mode (App:
  passkey, TOTP and email OTP as the mode permits; Org: passkey), the same table Governance applies;
  no per-operation method list is sent by the RP. The `amr` value emitted for each method is the
  value Access already emits for that method at sign-in; the implementation records the table of
  method, Security Mode and `amr` value in this spec before activation. The ceremony must verify the same subject as the transaction. Methods not allowed by the
  current Security Mode are refused server-side, including after a mode change between start and
  completion. Existing sign-in passkey verification code is reused where it already verifies an
  assertion for a known subject; the ceremony never signs anyone in.

  | Realm | Security Mode | Method | ID Token `amr` |
  | --- | --- | --- | --- |
  | App | Normal | Passkey | `passkey` |
  | App | Normal | Email OTP | `email` |
  | App | Normal | TOTP | `totp` |
  | App | Advanced | Passkey | `passkey` |
  | Org | Advanced | Passkey | `passkey` |

  TOTP is a step-up credential in the current Base FAPI profile.

- R-4 Completion: a successful ceremony records one step-up event (subject, `sid`, method, `amr`,
  `auth_time` from the database clock) and issues an authorization code bound to the transaction,
  the PAR DPoP key and PKCE, returned to the registered step-up callback with `state` and `iss`.
- R-5 Token response (revised 2026-11-20): redeeming a step-up code with DPoP, PKCE and client
  assertion returns `token_type: DPoP`, a short-lived `access_token` and an `id_token`. The ID Token
  has exactly the claim set of the Base FAPI sign-in ID Token of the same realm: `iss sub aud exp iat
  nbf auth_time nonce jti sid acr amr typ act`, plus `authentication_epoch` for App. Step-up values:
  `acr` is the class, `auth_time` the re-authentication time, `amr` the ceremony methods (R-3
  table), `jti` and `nonce` new. `sid`, `sub`, `typ`, `act` and `authentication_epoch` carry the
  same values as the session's sign-in ID Token. The sign-in issuer and verifier are not relaxed. No
  `refresh_token` is returned and no refresh token or grant is created, rotated or revoked. The code
  is single-use. Before issuing, Visa rechecks that the OP session (`sid`) is still live; a
  sign-out during the ceremony refuses the redemption.
- R-6 Errors: cancellation at Auth gives `error=access_denied`; a refused or unavailable method gives
  `error=unmet_authentication_requirements`; an expired transaction gives `error=access_denied`.
  Each is a redirect to the registered step-up callback with `state` and `iss`. Invalid
  `redirect_uri` or client never redirects.
- R-7 Audit: one durable record each for step-up requested, succeeded, cancelled and refused, with
  subject, client, `sid` digest and reason code; no raw codes, tokens or assertions.
- R-8 Realms: `app` and `org` use their own models and keys; an `app` step-up cannot complete an
  `org` transaction or the reverse.

## Acceptance

- AC-1: PAR with the canonical step-up request and `prompt=login` returns 201 for each realm and
  stores one step-up row linked to the pushed request.
- AC-1a: A step-up callback request without a step-up row, and a sign-in callback request with one,
  are refused at consumption without starting sign-in or sign-up.
- AC-2: PAR refuses: `claims` without `prompt=login`; other class; extra essential claims; malformed
  JSON; `acr_values` different from the class; `toggle_ref` with step-up; `claims` for a non-Base
  client.
- AC-3: Authorization with a step-up `request_uri` and a live OP session of the same subject reaches
  the Auth step-up ceremony; without a session it returns `login_required` to the callback; with a
  session of another subject or client it is refused.
- AC-4: A successful passkey ceremony (App and Org) returns a code to the callback; redemption
  returns an ID Token with the class, the new `auth_time`, `amr` and the original `sid`, and no
  `refresh_token`.
- AC-4a: The step-up ID Token passes the same FAPI ID Token verification as sign-in for each realm,
  with the claim values of R-5.
- AC-4b: A sign-out of the OP session between ceremony and redemption refuses the redemption.
- AC-5: After AC-4 the number of OP sessions, root tokens, device sessions, grants and refresh
  tokens of the subject is unchanged, and the existing refresh token still refreshes.
- AC-6: Cancellation at Auth returns `error=access_denied` with the original `state`; no code or
  event is created.
- AC-7: A method disallowed by the Security Mode is refused at Auth and at completion.
- AC-8: A step-up code cannot be redeemed twice, with another DPoP key, another verifier or by the
  other realm's client.
- AC-9: Sign-in through PAR without `claims` behaves exactly as before (existing sign-in tests pass).
- AC-10: Audit records exist for AC-4, AC-6 and AC-7 outcomes.

## Implementation units

1. Baseline: run the existing PAR, authorization, token, Base FAPI login and Auth sign-in passkey
   tests for both realms; record failures before changes.
2. PAR (R-1, R-1a): allowed parameters, per-realm step-up request tables (additive migrations),
   consumption by registered `redirect_uri`, tests.
3. Authorization branch (R-2, R-8) and admission with purpose `step_up`.
4. Auth ceremony (R-3) for both realms, reusing verified sign-in passkey assertion code.
5. Completion and token response (R-4, R-5) without root, grant or refresh creation.
6. Errors and audit (R-6, R-7).
7. Evidence record and documentation of the delivered behavior.
