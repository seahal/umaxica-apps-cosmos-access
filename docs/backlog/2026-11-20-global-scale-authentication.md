# Authentication at Global SNS Scale (2026-11-20)

Owner: Access with Governance. Status: open; analysis only, nothing decided. The owner's goal
(2026-11-20) is a global SNS larger than X. Scope excludes rate limiting, WAF and machine learning.
Load figures are rough desk estimates under stated assumptions, not measurements: 100 million
registered users, 30 million daily active, 10 million concurrently signed-in browsers.

## 1. Writes caused merely by staying signed in (largest risk)

- Browser refresh: `BROWSER_ACCESS_JWT_TTL` is 10 minutes and each refresh rotates the root.
  `RefreshTokenable#rotate_refresh!` updates the old row and **inserts a new row**, locking the
  device session. 10 M / 600 s is about 17,000 rotations/s, about 34,000 writes/s, about 1.5 billion
  new rows per day.
- Base periodic refresh (decided 2026-11-20): access tokens live 5 minutes, so 10 M Base sessions /
  300 s is about 33,000 token requests/s, each inserting replay records for the client assertion
  `jti` and the DPoP `jti` in PostgreSQL (deliberately not in a cache).
- Together roughly 100,000 writes/s on the App realm's single PostgreSQL writer, well beyond one
  writer.

Directions: separate token lifetime from the liveness-check interval (decide an acceptable logout
propagation delay, for example 15 minutes); rotate by updating one row with a generation counter
instead of inserting; make Back-Channel Logout the primary propagation and periodic checks a
fallback; move expiring replay records to partitioned tables or a TTL store; shard by user range.

## 2. Key rotation with a 60-minute stop

`docs/runbooks/jwt-key-rotation.md` (2026-11-20) runs planned rotation in a 60-minute maintenance
stop. At this scale that is a one-hour global sign-in outage. Make the no-downtime path
(pre-publish, wait `CACHE_TTL + MAX_STALE_TTL`) the normal procedure and keep the stop for
emergencies. Restarting after any stop sends every session to refresh at once (thundering herd);
spread checks with jitter.

## 3. Governance lookup on every sign-in

Sign-in peaks (thousands per second) hit Governance's single writer and couple Access availability
to Governance. Keep the data sign-in needs in Access as a replicated copy (the redundancy idea the
owner is still considering).

## 4. Email and SMS volume

`CLIENT_IDLE_TTL` is 8 hours, so many users sign in daily. With email OTP that is tens of millions
of messages per day (SES quota, deliverability, cost); SMS costs more. Raising passkey adoption is
the main lever for both cost and load.

## 5. Other

- Solid Queue jobs share PostgreSQL; purging ~1.5 billion rows/day is itself heavy.
- Back-Channel Logout fan-out grows with sign-outs times RPs.
- One region and one writer per realm: a database or regional failure stops sign-in globally.
- The concurrent session limit is enforced only by a model validation (COUNT per root creation, no
  database constraint); simultaneous creations can exceed it.
- Locales are `ja` and `en` only.

## Suggested order

1. Reduce steady-state writes (rotation inserts, liveness checks, replay records). This also sets
   the check interval for the Base periodic refresh now being implemented.
2. Make no-downtime key rotation the default.
3. Remove the sign-in-time dependency on Governance.
4. Grow passkey use to cut email/SMS.

## Correction to estimate 1 (2026-11-20)

No caller of `/edge/v0/token/refresh` that runs periodically was found in Access, Governance or the
edge apps; the browser refresh happens when the user touches Visa (sign-in, sign-out). Item 1's
browser figure is therefore a worst case that applies only if a client starts refreshing Visa
sessions on a timer. The Base figure depends on the check design: refreshing only when a request
arrives after the confirmation deadline makes load follow active users, not signed-in sessions.

## Direction for 1 billion registered and 100 million always-on users (for the owner to consider)

Principle: the database is touched only when state changes (sign-in, sign-out, sanction, permission
change); ordinary requests (millions per second) are verified by signature on CPU only. This
explains and continues the existing design choices that avoid the database: offline JWT verification
at RPs, edge token checks, DBSC, Jump.

1. **Revocation without per-request lookups.** A per-user authentication epoch (Access already has
   `authentication_epoch`) increments on sign-out, ban or credential change; tokens carry the epoch
   they were issued under. Changes are pushed (Back-Channel Logout or a revocation stream) to RPs,
   which keep the small set of revoked or raised epochs in memory or edge KV. Periodic checks become
   a safety net, run only when a request arrives, at a longer interval.
2. **Cells.** Partition users into independent cells (ID range or similar), each with its own
   database and Visa/Access stack, and a home cell and region per user routed at the edge. A cell
   failure affects only its users. Extends the existing RP cell idea to the OP side and serves the
   redundancy/SLO goal.
3. **Replay records off the main database.** Scope DPoP server nonces per cell or node and short
   windows so `jti` checks stay local (memory or TTL store); keep client-assertion `jti` in a
   per-cell store that expires by whole partitions.
4. **Events and audit as streams.** Sign-in history and audit go to an append-only stream and then
   immutable storage; the database holds current state only.
5. **No cross-service call at sign-in.** Replicate the Governance data sign-in needs into each cell.
6. **Passkeys first.** Email OTP at this scale breaks on cost and delivery.

Gaps between today's design and this direction: browser refresh inserts a row per rotation (move to
in-place generation updates); `jti` replay records written one by one to PostgreSQL; liveness via
`session_status` and periodic refresh (move to epoch plus push, checked on request); Governance
lookup at sign-in; Solid Queue sharing PostgreSQL; one region and one writer per realm.

Timing: after Milestone 1. Because the external interface is standard, moving the internals to cells
and epoch-based revocation does not change RPs. One near-term choice already fits: Base's periodic
refresh runs only when a request arrives after the deadline.

Open question for the owner: the acceptable delay for a sign-out or ban to reach RPs (for example 15
minutes), with immediate cases handled by push.
