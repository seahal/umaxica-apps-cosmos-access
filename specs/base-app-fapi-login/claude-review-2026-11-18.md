# Claude design review — 2026-11-18

Scope: Base App FAPI login spec, the three referenced ADRs, Access Jump issuer and Edge Jump
verifier/handler. Claude CLI performed a read-only review using Read/Grep/Glob only. The invocation
completed successfully. No implementation, browser test or conformance suite was performed. This
record summarizes the returned findings; dispositions are Codex's assessment, not Claude approval.
The review identified four High and eight Medium findings. Subsequent document corrections have not
been re-reviewed. Accepted ADRs have not been changed.

| ID  | Severity | Finding                                                                                                   | Disposition                                                                                                                                                                                                                                                                                     |
| --- | -------- | --------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| H-1 | High     | Automatic POST exception omitted initial PAR consumption                                                  | Spec amendment now explicitly includes it; ADR acceptance still required before implementation.                                                                                                                                                                                                 |
| H-2 | High     | self-only form-action can block cross-origin redirect chain                                               | Spec uses exact configured redirect-origin allowlist while form submission remains same-origin; Chromium/Firefox/Safari evidence required.                                                                                                                                                      |
| H-3 | High     | Standard conformance path may not exercise mandatory Jump path; rt ingress needs protocol review          | Open release blocker. Establish whether direct standard authorization/callback routing is required, with a scoped Jump ADR amendment if necessary. Do not create a special test-only bypass or claim a direct-path test proves the production path.                                             |
| H-4 | High     | Jump duplicates sensitive URLs in reusable signed payloads                                                | Cloudflare sinks explicitly added to canary audit. Open release blocker: assess shorter/non-reusable sensitive Jump transport versus direct callbacks, and document the selected transport before release. Existing 30-second reuse is not claimed safe merely because code/PAR are single-use. |
| M-1 | Medium   | Opaque-state amendment omitted lifetime, cookie storage and key-retention decisions                       | Proposed amendment now covers decisions 1–6, server-side PostgreSQL pending rows, digest storage and atomic claims. ADR approval still required.                                                                                                                                                |
| M-2 | Medium   | Sequence called Auth admission GET read-only despite retained Design D exception                          | Diagram corrected to the existing explicitly bounded consuming GET exception.                                                                                                                                                                                                                   |
| M-3 | Medium   | Automatic form deadline unspecified relative to 10-second result                                          | Spec caps operation reference at parent/result/PAR expiry; delayed scripts do not renew it; 9/10/11-second tests required.                                                                                                                                                                      |
| M-4 | Medium   | JWE KMS envelope/key-budget design lacks an accepted ADR                                                  | New key-management ADR acceptance is an implementation gate. Provisioning remains a deployment gate; review does not justify silently amending the signing ADR.                                                                                                                                 |
| M-5 | Medium   | Shared key defeats independence of client auth and sender constraint; retiring-key signing interpretation | Independence limitation now explicit. Open implementation decision: approve retiring keys signing only existing DPoP grants or require grant revocation/restart at cutover. Do not implement an assumed exception.                                                                              |
| M-6 | Medium   | Jump singleton-query list omits request_uri/iss/error                                                     | Visa ingress and Base callback must reject duplicate security parameters independently; tests must inject duplicates through Jump. No assumption that Jump performs these checks.                                                                                                               |
| M-7 | Medium   | Accepted/draft status could mislead implementers                                                          | Header now explicitly says draft and ADR amendments proposed, not accepted.                                                                                                                                                                                                                     |
| M-8 | Medium   | Mixed issuer metadata and suite PS256 support not established                                             | Open release blocker: define issuer/client conformance scope, truthful metadata and suite configuration; no weaker path for profile clients.                                                                                                                                                    |

## Evaluation boundaries

H-3's claim that an intermediate Jump Location automatically violates RFC 6749 is not adopted as a
proven normative conclusion. It is a compatibility/security issue requiring clause-level analysis
and actual deployed-path tests. Likewise a suite's supported modes/algorithms must be checked
against the selected version, not inferred from this review. H-2 browser behavior requires a real
browser check; the proposed allowlist removes reliance on a self-only redirect policy.

The review confirms local Jump length constants agree with the spec. It does not prove the final
configuration fits every request limit. JWE size calculations are illustrative only.

## Next review request

Review the corrected spec and unresolved H-3/H-4/M-4/M-5/M-8 dispositions. Decide the real
production transport and key-retirement contract before implementing those dependencies. Verify
automatic POST scope and CSP with a real browser prototype only when implementation is authorized.
Require separate AS/client/resource conformance evidence and the actual Base -> Visa -> Auth -> Visa
-> Base browser journey. No release approval or FAPI certification is recorded here.

## Subsequent design dispositions — pending Claude re-review

The owner requested concrete resolutions prioritizing FAPI, without implementation. These are
Codex's subsequent design choices, not retroactive changes to Claude's findings or approval.

- **H-3:** Select direct HTTPS navigation for the entire Base/Visa/Auth login journey. No Jump, rt
  ingress adapter or test-only bypass. A scoped Design D/Jump ADR amendment is required. Use the
  same endpoints and enforcement in production and conformance tests, plus actual browser evidence.
- **H-4:** Remove Jump's additional recipient and signed copies entirely. Suppress sensitive capture
  at each CDN/WAF/origin/APM collector, verify with canaries, clean callback URLs and retain strict
  expiry/single-consumption controls. A collector that cannot meet the policy blocks deployment.
  Browser/history/extension leakage and FAPI 6.4/6.5 remain residual threats, not solved by DPoP.
- **M-5:** Keep one repository signing key active. At rotation pause/fence/drain affected clients,
  invalidate pending attempts, revoke old-jkt grants and enforce denial including pre-signed proofs,
  disable old signing, then activate the new generation. Retain public verification keys only. No
  old-key DPoP signing or grant rebind; interrupted flows restart authorization. Approve the
  explicit signing-ADR clarification and test partial failures before implementing this operation.
- **M-6:** Direct Visa/Base endpoints reject duplicate security parameters and rt themselves; no
  test or security guarantee relies on Jump's singleton-query list.

Remaining gates are ADR acceptance, key-management ADR, deployment sink configuration, complete
issuer/metadata scope (M-8), runtime/conformance tests and independent re-review. Design selection
is not evidence that those gates have passed. Ask Claude to review these resolutions against the
whole spec, especially loss of Jump-supplied controls, fail-closed distributed revocation and the
availability cost of repository-wide key cutover. Do not implement as part of that review.

## Owner review and clarification (2026-11-18)

The owner reported Claude's review of the revised spec and selected these decisions.

1. User actions redirect with 303 to GET.
2. Base, Visa and Auth serve script-free login with script-src 'none'. The owner withdrew automatic
   POST for PAR consumption, silent SSO and result finalization. Only Base start and Auth credential
   submission are browser POSTs. System transitions use Design D continuation GETs.
3. First Visa authorization GET atomically consumes the jti and binds the transaction to its
   browser. Only this GET may return the original Location to that browser before the 60-second
   request_uri expiry. Other browsers are refused. An expired Auth reference requires a new login
   and is never reissued. Neither PostgreSQL nor Valkey stores the request_uri.
4. Accept the shared repository signing-key risk. Compromise stops all trusting surfaces. No
   standby, dual signing or degraded operation. Access JWE compromise follows the same rule.
5. Rotate JWE issuance keys daily. Monitor per-key issuance, alert at 2^20 and investigate. No
   durable usage counter, quota allocation or automatic stop on this alert.

## Subsequent owner decision on PAR storage

The owner replaced JWE-based PAR with a short random request URI and a 60-second validated record in
Visa PostgreSQL. This supersedes M-4 and the PAR encryption aspects of owner decisions 3–5 above,
including the daily JWE rotation and per-key issuance alert. The first authorization GET consumes
the row once. Before expiry the bound browser receives the original Location. A foreign browser is
refused and an expired Auth reference requires a fresh login. The signing key compromise policy
remains applicable to signing. This records the owner's decision following the earlier review.
Implementation and runtime verification are pending.

## External review disposition and owner decision

The owner approved M-1: only missing-cookie initial Visa/Auth admission uses a non-consuming
same-host 303. Verify the echoed cookie before consuming and bound retries to one bootstrap.

H-1 reopens CSP interoperability for browser testing. H-2/H-3 require final generation fencing and
atomic sid binding/tombstone handling. H-4 separates response_type from code activation. H-5 moves
legacy drain ahead of CHECK installation. H-6 disables session-route edge caching. H-7 fences
promotion and uncertain recovery. M-2 fixes lock-time, remaining lifetime and replay retention. M-3
documents lost-cookie recovery and unredeemed authority. M-4 pins Base's profile and discovery. M-5
restricts audience and labels local assurance. M-6 adds admission ceilings and digest lock ordering.
M-7 inventories Base, viewer and origin TLS. See the spec's Additional review acceptance criteria
for all ten scenarios and final states. Design dispositions await implementation and verification.
CSP behavior, deployed CDN configuration and failover guarantees require evidence. No browser or
conformance results were supplied by this review.

## Owner decisions following review (2026-11-18)

- M-4: Base App is the first mandatory FAPI registration. All remaining first-party Visa RPs must
  migrate or be retired. Incompatible registrations stay disabled. The undeployed system permits a
  breaking cutover without a legacy compatibility mode.
- H-7: if consumption or revocation history cannot be verified, stop the affected trust scope,
  invalidate uncertain authority, verify rejection across consumers and require fresh
  authentication. Availability loss and reauthentication are explicitly accepted. These are approved
  design decisions. Rollout coverage and recovery drills remain to be verified.

Owner clarification: remove the superseded login implementation, including compatibility branches
and switches, from the deliverable. Discard pre-cutover authorization codes and verify refusal at
exchange. A failed release stays stopped until the FAPI path is repaired.

N-8 owner disposition: accepted. If Auth has not admitted the browser by handoff issuance + 10
seconds, refuse the expired reference and restart login at Base. A same-browser Visa retry before
PAR expiry returns the original Location. Successful admission starts a separately timed ceremony.

## Subsequent design review N-1 through N-6 and N-9

N-1 moves the authorization-code digest, deadline and redemption authority into the realm DB. N-2
defines four bootstrap ticket tables, single issuance and cleanup. N-3 names the RP attempt, active
binding and tombstone tables and their lock order. N-4 defines the trusted single error return
versus local 400. N-5 bounds login-only grant authority and distinguishes grant, RP session and root
quotas. N-6 supplies a per-file migration inventory and applies opaque state to every migrated RP.
N-9 fixes the Discovery field values and public-endpoint acceptance criteria. See the named sections
in spec.md and the governing ADRs.

These are design dispositions. Browser redirect/CSP, Fetch Metadata and cookie-disabled journeys
need Chromium/Firefox/Safari evidence. CDN forwarding/cache isolation, deployed discovery, database
promotion/replay continuity, actual concurrency and cleanup behavior require deployment or
integration evidence. No runtime/conformance results are claimed.

## Follow-up adversarial review dispositions

Auth ticket completion now specifies the exact reference-index digest, parent transaction column and
atomic cross-worker lookup/consume contract. Concurrent initial Set-Cookie responses may interrupt
login; rejection cannot mutate the other attempt. The silent-success receipt is treated as a
credential in live storage, logs and backups. The admission quota counts live pending rows only.
Silent completion distinguishes expired PAR from an expired reusable session. See the spec and
continuation/PAR ADRs for observable acceptance outcomes. Cross-worker execution, browser response
ordering, deployed DB permissions, backup access and telemetry inspection remain unverified.

## Owner decision: concurrent login starts

For a shared browser/RP slot the first committed admission remains active, including during token
exchange. Reject later starts before PAR and ask that tab to restart manually. This supersedes the
earlier last-start-wins example. Verify unchanged attempt ID, pending state, winner cookies and
final session after delayed loser responses. Race tests and real browser cookie-order observations
remain pending.

## Final adversarial review against 35de4ba77

The reviewer considered Access WP1–WP6 ready to start, WP7 admission conditional on an abandonment
decision, and release conditional on session arbitration and deployment evidence. These are review
findings. No runtime or standards certification was performed in this follow-up.

| Finding              | Design disposition                                                                                                                                                                                                                                    |
| -------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| F-1, abandoned start | Owner approved explicit cancel-and-restart on 2026-11-18. Ordinary starts preserve the first attempt. See the decision below.                                                                                                                         |
| F-3, capacity        | Apply the accepted root waiting-slot amendment. One session-limit resolution permits user-selected removal or cancellation. A second waiting attempt is refused. Verify selected removal, recheck, promotion and cancellation with the real ceremony. |
| F-4, recovery        | Apply the uncertain-history stop and reauthentication rule to Valkey auth_state and its in-flight parents. Exercise promotion with a previously consumed admission.                                                                                   |
| F-5, ADR provenance  | The N-1 and migrated RP storage sections identify the owner's request and the recording commit. The owner approved both sections on 2026-11-18.                                                                                                       |
| F-6, Discovery       | Pin issuer JWKS URL, public subjects, and PS256 for ID token and token endpoint authentication signatures. Preserve the documented PS256-only certification boundary.                                                                                 |
| F-7, worktree        | The reported five unrelated changes predate this review. Scope the documentation commit by path.                                                                                                                                                      |

## Owner decision on F-1 (2026-11-18)

The owner approved the Base sign form's explicit cancel-and-restart action. It replaces the proven
current attempt in one user POST. An ordinary retry leaves the earlier tab's callback usable. Once
cancellation commits, that attempt's callback cannot change the replacement. If session commit wins
the race, the stale restart preserves the session. This resolves the WP7 abandonment decision. The
one-click journey and both commit orders remain runtime acceptance cases.

## Re-review of e8e0f8e1f and owner dispositions (2026-11-18)

Claude reported F-1, F-3, F-4 and F-6 resolved. The owner approved both F-5 ADR sections.

## Owner decision on Base slot conflicts (2026-11-18)

Base uses the fixed host-only slot handle and opaque state for ordinary sign-up and sign-in. Refuse
ambiguous input before exchange and preserve the first live attempt in a slot. Explicit
cancel-and-restart addresses abandonment. A live local session blocks competing callbacks, including
same-subject callbacks. Independent first visits have the limit documented in the
[RP state ADR](../../adr/rp-oidc-state-and-return-target.md#base-sign-up-and-sign-in-slot). H-A,
M-C, M-D and the counter-specific G-2 acceptance criteria no longer apply. Verify the canonical
callback, slot refusals, both logout/commit orders and disabled step-up at cutover. Browser, edge
and recovery evidence remain outstanding.

## Final review of bfcf1e923 (2026-11-18)

Claude considered the simplified login design ready for implementation. The owner accepts temporary
loss of Base App and Org step-up at cutover and requires verified FAPI reactivation on both before
overall completion (AC-9). Runtime acceptance remains open.

## Owner decision on slot admission (2026-11-18)

GET renders the Rails form. A rate-limited, CSRF-validated start returns a live session to the
product before admission. Otherwise an admitted POST generates or reuses an unsigned 256-bit marker
and sets it only on the successful Visa redirect. A partial unique index on active attempts and a
transaction lock per handle/RP enforce mutual exclusion, including when the first row does not yet
exist. The immutable attempt ID fences cancellation and late workers. Two simultaneous first POSTs
without a handle retain the documented cross-account limitation. Protocol signing, logout tombstones
and mandatory step-up restoration retain their separate purposes.

## Adversarial review of a0071441e and owner decisions (2026-11-18)

Claude found conditional implementation readiness. The owner approved the following dispositions.
The independent slot cookie, per-handle admission lock and immutable attempt ID remain in use.

| Finding                               | Disposition for implementation                                                                                                                                             |
| ------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| S-1, PAR completes after cancellation | Redirect locally to /sign/interruption with no-store and no Set-Cookie. A delayed PAR outcome cannot change the replacement.                                               |
| S-2, exchange close to expiry         | Before the claim, require the full exchange timeout plus commit allowance on the DB clock. Recheck the original strict deadline under the final locks.                     |
| S-3, duplicate callback               | Exchanging shows processing without another exchange. Completed reaches the product only with that attempt's verified live session. Never reissue a cookie.                |
| S-4, restart form                     | A competing POST redirects to GET /sign; bind the restart form to its exact attempt ID and CSRF. A stale or expired restart redirects back without starting a replacement. |

The [WP7 acceptance cases](spec.md#wp7-acceptance-for-s-1-through-s-4) require separate DB
connections/workers and real browser response-order evidence. Implementation and verification remain
outstanding.
