# Choose shared challenge consumption per ceremony (WA-006)

Owner: Access Auth and Visa. Status: App FAPI passkey sign-in uses a PostgreSQL consumption receipt. Other ceremonies remain open.

At the [audit baseline](2026-11-18-webauthn-verifier-contracts.md), the same-session store
removed entries from a Rails CookieStore collection. The gem generated a 32-byte challenge.
The store generated a separate 16-byte random lookup ID, kept up to five entries, and rejected
at the ten-minute deadline. Its local deletion cannot establish consumption across workers.
The retained concern used the authentication challenge purpose for MFA while choosing UV
separately. No public controller issued these challenges.
[Store](../../app/services/webauthn/challenge_store.rb) and
[ceremony concern](../../app/controllers/concerns/passkey_ceremony_context.rb).

## App FAPI passkey sign-in

The existing encrypted cookie carries the challenge and its bindings. The App OP writer
spends the opaque challenge reference through the existing unique consumed-JTI ledger.
The database clock sets the expiry decision. Validation of the actor, origin, RP ID, realm
and purpose precedes the insert. A stale cookie cannot replay a challenge or opt in to the
new flow. The existing receipt purge removes expired entries.

## Decision before reconnecting a ceremony

Map registration, direct sign-in, MFA, emergency sign-in and operation-scoped step-up to their
owners. Evaluate reuse of the [DB-backed step-up implementation](../../app/models/concerns/step_up_session_consumable.rb),
which locks the session and transaction and uses the DB clock. The registration-result replay
record covers a later handoff. Define which store owns each consumption, what an authorized
failure burns, and what survives an outer rollback. Agree on capacity, cleanup and restart of
in-flight ceremonies before selecting a schema or rollout. An older cookie must never restore
authority after cutover.

## Acceptance when the workflow exists

- Bind issuance to the browser session, realm, RP ID, exact origin, purpose, known actor and
  applicable operation. Verify refusal across flows, sessions and actors. An unrelated caller
  must leave the owner's usable challenge intact.
- Exercise expiry immediately before, at and after its deadline. Check cleanup and capacity.
- Through the real session middleware, verify that an old cookie cannot restore a consumed
  challenge. Use independent store connections and a barrier to verify at most one successful
  consumption under contention. Check the final authorization effect and rollback behavior.
- The audited race test established uniqueness of generated references. Preserve it and add
  separate evidence for competing consumers. [Reference race test](../../test/models/op_step_up_passkey_reference_race_test.rb).
