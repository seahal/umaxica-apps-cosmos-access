# Visa: Consent Screen in the Authorization State Machine (2026-11-20)

Owner: Access (`visa`). Status: open; needs re-investigation before implementation, like the other
blockers (owner, 2026-11-20). Related: FAPI 2.0 Security Profile 5.3.2.2-13 (the authorization
server should give end-users the information needed for an informed consent decision); OpenID
Connect Core 3.1.2.4 and 3.1.2.6 (`consent_required`).

## Problem

Visa has no consent step. After Auth authenticates the user, Visa issues the authorization code
without showing which RP receives which scopes, and `prompt=none` cannot answer `consent_required`.

## Where it fits (candidate, from a reading on 2026-11-20)

Current machine (`docs/mermaid/idp-client-oidc-authorization.mmd`, operator equivalent):
`pending -> authenticated -> consumed`, with `canceled` reachable before finalization.

Insert a consent check between `authenticated` and `consumed`:

- consent on record for this subject, client and scope set -> continue to `consumed`;
- first time or wider scopes -> consent screen -> allow -> `consumed`; decline -> `canceled`
  (`access_denied` through the existing cancellation path);
- `prompt=none` without consent -> `consent_required` to the RP.

Existing parts that can be reused:

- the Visa result page (`/oidc/result`): GET already renders a same-origin POST continuation and the
  protected POST finalizes and issues the code; the GET page can carry the consent and the POST
  becomes "allow";
- the cancellation path (`issue_cancellation!` -> `access_denied`) for "decline";
- `BaseFapiSilentAuthorization` for the `consent_required` check on `prompt=none`.

New or affected:

- a durable consent record per subject, client and scope set. `op_app_grants` / `op_org_grants` have
  `oidc_scope` but are per device session and are revoked at sign-out, so they cannot hold consent;
- `OidcAuthorizationResultFinalizer` and `finalize_base!` call the consent check before code
  issuance;
- the state diagrams and `docs/mermaid/idp-state-machine-transition-inventory.md` change in the same
  change (AGENTS.md);
- decide whether the Org realm (operators) also asks for consent;
- the consent page is an explicit exception to "Visa shows as few screens as possible"; it appears
  only on first use or when scopes widen, and follows `DESIGN.md`.

## Before implementation

Re-investigate the state machine and finalization code at that time (both are under active change),
then decide the consent record's owner and shape, the Org rule and the wording.
