# Visa `session_status` → RFC 7662 Introspection — Codex Prompts (2026-11-20)

> **Superseded (owner, 2026-11-20):** Phase 1 stands (done). Phase 2b is cancelled; Base liveness
> moves to periodic refresh instead
> (`../umaxica-apps-cosmos-governance/plans/2026-11-20-periodic-refresh-instead-of-introspection.md`).
> Phase 2a was already implemented and committed (`5875658e3`, "Add Visa token introspection for App
> and Org") before the cancellation. It stays as an optional standard endpoint, not on Base's
> required path, until the owner decides whether to keep or remove it.

Decision: `adr/standards-only-op-and-library-based-rps.md`, section "Transitional mechanism: Visa
`session_status`". Two phases: phase 1 (Governance) stops requiring `session_status` for sign-in;
phase 2 (Access then Governance) replaces it with introspection and removes it. Do not push.
Preserve unrelated uncommitted work. Follow each repository's AGENTS.md.

## Phase 1 — Governance: stop gating sign-in on `session_status`

```text
In umaxica-apps-cosmos-governance, make Base sign-in independent of Visa's non-standard
POST /oidc/session_status, per ../umaxica-apps-cosmos-access/adr/standards-only-op-and-library-based-rps.md
("Transitional mechanism", items 2 and 3). Keep the architecture; keep periodic rechecks.

1. Base sign-in commits from the standard authorization code exchange and ID Token validation
   alone. Remove the requirement for a fresh Visa status before committing a sign-in
   (introduced around commits 5eb667a35 "Confirm Visa session before committing Base login" and
   121c1828c "Require a fresh Visa status for Base browser sessions"). Keep the other callback
   checks (state, nonce, iss, PKCE, DPoP, stale-authentication refusal from c5b142c1a).
2. After sign-in, periodic rechecks may keep using session_status. A positive answer never extends
   a session beyond its existing bounded deadline; a stop answer ends the session.
3. When Visa is unreachable, an established session stays usable only until the bounded deadline it
   already holds (no longer than the Visa access JWT lifetime, about 5 min + 30 s), then requires
   re-authentication. Keep the existing tests for this (70461e616, 738fe04a5, a2f21de2b) aligned.
4. Tests: sign-in succeeds with session_status unavailable or returning 503; a stop answer after
   sign-in ends the session; outage keeps the session only until its deadline (just before, at,
   just after); a stale or replayed status is refused as today.
5. Update the Base docs/ADRs that describe the sign-in gate. Run bin/rubocop and the affected tests;
   report pre-existing failures separately. Commit, do not push.
```

## Phase 2a — Access: add RFC 7662 introspection

```text
In umaxica-apps-cosmos-access, add OAuth 2.0 Token Introspection (RFC 7662) for App and Org Visa,
per adr/standards-only-op-and-library-based-rps.md ("Transitional mechanism", item 4). Keep the
architecture and reuse the root/stop checks behind app/controllers/visa/session_statuses_controller.rb.

1. POST /oauth/introspect on each Visa realm. Client authentication with private_key_jwt only (same
   verifier as the token endpoint, including the C1 assertion contract). Form-encoded `token` and
   optional `token_type_hint` (access_token, refresh_token).
2. Answer only for tokens issued to the authenticated client; anything else returns
   {"active": false}. Active answers carry the RFC 7662 members you can state truthfully (active,
   client_id, sub, exp, iat, scope, token_type, cnf.jkt for DPoP-bound tokens, iss, aud, sid).
   Inactive when the root or grant is stopped, revoked or expired. Cache-Control: no-store. Apply
   the FQDN availability gate and rate limits like the token endpoint.
3. Advertise introspection_endpoint and introspection_endpoint_auth_methods_supported
   ["private_key_jwt"] in OIDC discovery (and in RFC 8414 metadata if it exists by then). Advertise
   nothing you do not enforce.
4. Tests: active token of the caller; token of another client -> inactive; stopped root, revoked
   grant, expired token -> inactive; bad or missing client assertion -> 401 invalid_client;
   unknown/malformed token -> inactive; no-store header. Run bin/rubocop and affected tests.
5. Do not remove session_status yet. Commit, do not push.
```

## Phase 2b — Governance: switch rechecks to introspection, then remove `session_status`

```text
After Phase 2a is merged in Access: in umaxica-apps-cosmos-governance, switch Base's periodic Visa
rechecks from POST /oidc/session_status to RFC 7662 introspection, reading introspection_endpoint
from Visa's discovery document (G1). Same semantics as Phase 1 (positive never extends a session;
stop ends it; outage keeps it only until the bounded deadline). Remove Base's session_status client
and its tests. Then, in Access, remove POST /oidc/session_status, its controller, route and tests,
and update the ADR's transitional section to record the removal. Commit each repository separately;
do not push.
```

## Order

Phase 1 now (independent). Phase 2a can run in parallel with the FAPI work orders
(`plans/2026-11-20-fapi-conformance-work-orders.md`); it depends on the C1 assertion contract only
through the shared verifier. Phase 2b after 2a.
