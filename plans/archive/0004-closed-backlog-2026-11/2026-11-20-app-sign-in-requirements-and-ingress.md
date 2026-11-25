# App sign-in requirements and ingress

Archive note: closed and archived on 2026-11-23 (App sign-flow gap items 4 and 5 resolved).

Source: App sign-flow gap work order, items 4 and 5.

## Sign-in requirements

The legacy `SignInCheckpointParticipant` accepted optional evaluators and advanced to
`SELECTOR_PENDING` when clear. Both production call sites at `f84c87b06` pass no evaluators. No
standalone legacy checks need wiring through `/sign/in/check`. Account eligibility and withdrawal
checks already run before RP session commit in Governance `BaseFapiLoginFinalizer#account_refusal`.
The same finalizer checks the App authentication epoch. Step-up and avatar selection remain separate
work items. Leave the unavailable legacy page as-is.

### Review against split baseline `308af3589`

| Check or transition                                              | Where it runs in Base App FAPI                                                                                                                                                                                                                           |
| ---------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Require a valid Auth ceremony and reject an out-of-phase request | Auth `BaseFapiAuthAdmission` redeems the Visa admission. App credential controllers require that admission and the appropriate entry intent. Visa verifies the browser binding on the result.                                                            |
| Refuse an ineligible account                                     | Governance `BaseFapiLoginFinalizer#account_refusal` calls `sign_in_allowed?` under the actor lock before writing the Base session. It covers inactive, blocked, and unfinished accounts. Governance's credential proof boundary also checks eligibility. |
| Refuse a withdrawal in progress or stale authentication          | The same finalizer checks the withdrawal state and active withdrawal flow, and compares the App authentication epoch from the ID token with the current account epoch.                                                                                   |
| Resolve a full session limit                                     | Visa App `OidcAuthorizationResultFinalizer` pauses for the user's session selection before issuing the authorization code.                                                                                                                               |
| Evaluate additional legacy checkpoint items                      | Both call sites at `308af3589` constructed `SignInCheckpointParticipant` without evaluators. The checkpoint controlled sequence progression and had no additional account requirements to restore.                                                       |

Requirements review complete. `GET /sign/in/check` continues to refuse requests. The Base App FAPI
flow proceeds through Visa's result and the Base callback.

## Sign-in ingress

Resolved by A4/C2. Visa App and Org require a pushed authorization request before issuing an Auth
handoff. Valid direct authorization requests fail locally with `invalid_request`, including
`prompt=none`. Protocol errors for malformed requests retain the existing redirect-target
validation. Base App and Org still redeem the browser-bound PAR through Auth's `/ceremony_bindings`.

A4 removed both Visa sentry callers and the old App route. A5 removed the Org route and extended PAR
consumption to registered code-flow clients using private_key_jwt in the matching realm.

At `308af3589`, Visa sent the initial sign-in handoff and the sign-in target of the old switch
through Jump to Auth's `/sign/in/sentry`. Auth checked sign-entry availability before forwarding the
handoff to `/sign/in`. The current App toggle starts a new PAR through Base.
