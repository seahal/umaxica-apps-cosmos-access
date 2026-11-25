# Visa OIDC authorization transaction state

Visa owns the OIDC authorization transaction for each surface-local ticket database. A normal
transaction has one irreversible lifecycle:

```text
pending -> authenticated -> consumed
```

Only a pending, unexpired transaction may accept an authentication result. Registration is
serialized by a row lock and rejects every other state, including an already authenticated
transaction; an accepted result cannot replace the actor, session, or authentication metadata of an
earlier result.

Only an authenticated, unexpired transaction may be consumed. Consumption is serialized by the same
transaction row lock and cannot restore or replace a terminal state. Expired transactions cannot be
authenticated or consumed.

State writers and durable result/grant writers read the owning transaction database clock after
locking the parent row. The authentication event timestamp remains event evidence from the completed
ceremony; it does not select the parent transaction's decision time. Cross-database callers do not
pass their clock into these writers.

The three concrete transaction models remain surface-local (`ClientOidcAuthorizationTransaction`,
`VisitorOidcAuthorizationTransaction`, and `OperatorOidcAuthorizationTransaction`); their persisted
history is distinct from current route ownership and is covered by the deferred model/database
inventory. The model state machine is independent of Auth-local ceremony continuity. Auth receives
and returns only purpose- and surface-bound opaque protocol state; it does not own the Visa
transaction, Root Session, or external RP Session authority. Registered external relying parties
receive the authorization response through callback routes in their own repositories; they do not
create local RP routes in Access.

For registered external browser RP client IDs, an ordinary authorization request is recorded with
the neutral `authentication` intent even if a caller supplies `screen_hint=signup` or
`screen_hint=signin`. The RP therefore does not select the credential ceremony. The current neutral
handoff enters Auth through its sign-in route, where Auth retains its existing internal Sign in /
Sign up choice and special-purpose ceremonies remain separate. User-approved external RP
registrations retain their registered redirect URIs and client-specific behavior; those
registrations do not add local callback routes or browser sessions to Access.

The state transition checks are exercised through the public coordinator/model API, including
authenticated-result overwrite rejection and concurrent result registration. Authorization-code
issuance, callback completion, and token/session commit ordering remain separate controls and are
verified by their later execution phases.

## App and Org authorization code replay

A successful login code exchange claims the transaction and records the newly issued RP grant in
the same writer transaction. Each realm enforces one issuance record per authorization transaction
and per grant. Removing the authorization transaction removes its issuance record.

The token endpoint rejects all redeemed codes. It stops the recorded login grant only after the
code, registered client and redirect URI, DPoP binding, and PKCE verifier are authenticated under the
transaction and code locks. This stop is eligible strictly before code expiry plus 15 minutes,
measured on the writer database. Code expiry still bounds first exchange. Replay does not change
other grants or the browser root. Historical redemptions without an issuance record are refused
without guessing the grant.

Authenticated Step-Up replays are audited refusals. A Step-Up code uses an existing login grant;
that grant and its parent retain their authority, and issued Step-Up tokens retain their lifetimes.
Audit events use fixed reasons and exclude the code, verifier, and proof.
