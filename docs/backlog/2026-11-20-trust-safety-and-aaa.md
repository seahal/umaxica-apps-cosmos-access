# Trust and Safety, and Audit-Grade AAA (2026-11-20)

Owner: Governance (enforcement, identity history) with Access (sessions, sign-in evidence). Status:
open; a mapping of existing parts against the owner's goals, nothing decided. The owner wants,
inside Rails rather than in a WAF or CDN: account bans and suspensions, taking away sign-in, users'
past history, and authentication, authorization and accounting (AAA) that withstands audit.

## Existing building blocks (names from code and ADRs, read 2026-11-20)

| Goal                 | Parts                                                                                                                                                                                                                                         |
| -------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Bans and suspensions | Governance `AppEnforcementCase`, `AppEnforcementPrincipalEffect`, `AppEnforcementIdentifierEffect`, `AppEnforcementAuthenticationMethodEffect`, `AppEnforcementAppeal`; ADRs `administrative-access-lock.md`, `authentication-method-lock.md` |
| Taking away sign-in  | Access `OpAuthorityStopCommitter` with causes `administrative` and `identity_stop` and scope `all_roots_of_principal`; the Governance-to-Visa push receiver was removed on 2026-11-23, and no pull replacement is implemented |
| Ban-evasion signals  | `area_*_occurrence` (IP, email, telephone, domain, postal code)                                                                                                                                                                               |
| History and audit    | Chronicle (`chronicle`, `chronicle_record`, retention policy, visibility); ADRs `chronicle-tamper-resistance.md`, `chronicle-audit-implementation-guidance.md`; ChainSeal signing runbook                                                     |
| Staff authority      | Operator capabilities and step-up before sensitive actions                                                                                                                                                                                    |

## Gaps to verify or design

1. **Speed of a ban at RPs.** Access stops sign-in at once, but RPs learn of it only at the next
   periodic refresh (up to about five minutes) while Back-Channel Logout is deferred. If bans must
   take effect immediately, raise Back-Channel Logout's priority.
2. **Graduated, time-limited sanctions.** Warning, feature restriction (no posting, no DMs),
   temporary suspension with an end time, permanent ban. Verify whether the enforcement effects can
   express feature-level restrictions and durations, not only a full sign-in stop.
3. **User-visible history.** Recent sign-ins (device, approximate place, time) and "end this
   session" for unrecognised activity. The session-limit resolution screen is a partial base.
4. **Access to history is itself audited.** Record every staff view of a user's history; restrict
   viewing by role (`chronicle_visibility` is the likely base; extent unverified).
5. **Audit volume at scale.** Billions of events per day do not stay in PostgreSQL. Typical design:
   recent events in the database; older events exported to immutable storage (for example S3 Object
   Lock) with ChainSeal proving continuity.
6. **Erasure versus retention.** Withdrawal and privacy-law deletion against audit retention; for
   example pseudonymise personal fields and keep the record (`withdrawal_personal_data_anonymizer`
   is a base). Write the rule down.
7. **Four-eyes approval** for heavy sanctions such as permanent bans.

## Next step

Read the enforcement, Chronicle and authority-stop code and ADRs against items 1-7 and report what
is done, what is missing and what needs an owner decision (same format as the FAPI gap review).

## Hard problems of audit-grade AAA (discussion with the owner, 2026-11-20)

Building AAA from the existing parts is feasible; the difficulty is where the three As collide with
each other, with scale and with privacy.

1. **Atomicity of action and record.** A ban that commits without its audit record cannot be proven;
   a record without the action documents something that did not happen. Chronicle is a separate
   database, and `adr/authentication-security-mode.md` already notes that operations writing target
   state and step-up evidence to separate databases cannot commit atomically. Use the outbox pattern
   everywhere: write "what must be recorded" in the same transaction as the action and deliver it to
   the audit store afterwards (`chronicle_outbox_entry` is the base).
2. **Volume and cost.** Audit records cannot be sampled. Split events into must-audit (sign-in,
   permission changes, sanctions, staff actions, views of personal data) and operational logs.
3. **Privacy against accountability.** Records themselves hold personal data (IP, device,
   behaviour); deletion duties collide with retention; storage location and period differ by
   country. Split each record into identifying fields and factual fields so erasure pseudonymises
   the former and keeps the latter.
4. **Tamper evidence at scale.** A single hash chain serialises writes. Use one chain per shard and
   periodically sign or publish the chain heads together; keep the signing key in an HSM/KMS.
5. **Attribution.** Shared or support access, and AI agents (MCP clients) acting for a user. Records
   must carry the delegation chain, "who authorised what to act" (like the RFC 8693 `act` claim);
   design it before adopting MCP.
6. **Authorization latency.** RPs decide with token claims that stay stale until expiry (five
   minutes). Decide per action weight how much delay is acceptable; for heavy actions check current
   state or rely on immediate notification.
7. **Watching the watchers.** People with database access can delete records; administrators can
   read or alter their own trail. Separate operator and auditor roles, record and alert every
   break-glass use, require two approvals for heavy sanctions.
8. **Proving completeness.** Audits need evidence that nothing is missing: sequence numbers or chain
   continuity that detect gaps. Verify whether ChainSeal provides this.
9. **Keep audit off the hot path.** Synchronous audit writes on sign-in slow everything; inside the
   main transaction only enqueue the outbox entry.

Decide first:

1. The audit event catalogue: what, which fields, how long, and the identifying/factual split.
2. The outbox pattern as a system-wide rule for action-record atomicity.
3. Maximum authorization latency per action weight (immediate, five minutes, ...).
4. The delegation record for MCP and proxy actions.
5. Role separation and two-person approval: who may sanction, who may read records.
