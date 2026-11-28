# ID Token Carries Only Standard Claims (2026-11-29)

## Status

Rejected (2026-11-29, owner, in conversation). Accepted earlier the same day and reversed before the
change was committed: the ID Token keeps `typ`, `act` and `authentication_epoch`.

## Context

Visa's ID Token payload carries three claims that no OpenID specification defines for an ID Token:

- `typ` = `id-token+jwt`, a copy of the JOSE header `typ`.
- `act` = the realm (`client` or `operator`). RFC 8693 section 4.1 defines `act` as a JSON object
  naming the acting party, so a string realm conflicts with the registered meaning.
- `authentication_epoch`, the authority-stop counter of the authenticated root (APP only).

The OpenID Foundation FAPI 2.0 module `happy-flow` reported each of them as
`EnsureIdTokenDoesNotContainNonRequestedClaims` warnings
(`evidence/2026-11-27-oidf-fapi2-happy-flow-P7K3.md`), and
`docs/backlog/2026-11-23-oidc-endpoint-conformance-and-dpop-hardening.md` item 6 had recorded the
`typ` and `act` conflict. The proposal removed all three from `SecurityJwtOidcIdTokenCodec` and
`OidcIdTokenIssuer`.

## Why the removal was reversed

With the removal deployed in development on 2026-11-29, every Base App sign-in through the cockpit
RP (`base-app-ww`) failed after a successful token response. Cockpit logged
`oidc.base_fapi.login_exchange_failed` with `reason: id_token_rejected`, and showed its sign-in
interruption page.

The first-party Base RP in `umaxica-apps-cosmos-cockpit` depends on these claims:

- `OidcOpIdTokenVerifier` requires `typ`, `act` and, for the APP realm, `authentication_epoch` in
  its FAPI profile, and rejects an ID Token without them.
- `BaseFapiLoginFinalizer` and `RpStepUpEvidenceInstaller` compare the ID Token
  `authentication_epoch` with the RP's stored actor epoch. This is a security control: an epoch
  mismatch refuses a login or step-up issued before an authority stop.

The earlier statement that `authentication_epoch` "was never read" held for Visa only. Dropping the
claim from Access alone would break sign-in, and relaxing cockpit's requirement would silently
remove its authority-stop check.

## Decision

- Keep `typ`, `act` and `authentication_epoch` in the ID Token, and keep `decode` checking `typ` and
  `act`.
- Treat the OIDF `EnsureIdTokenDoesNotContainNonRequestedClaims` results for these claims as known
  warnings, not failures.

## Revisit conditions

Removing the claims needs a coordinated change: cockpit (and any other first-party RP) first obtains
the authentication epoch through another verified channel and stops requiring `typ` and `act`, and
only then does Access stop emitting them.
