# Closed Backlog Entries (2026-11)

Archival note: these frozen snapshots preserve closed, superseded, absorbed, or duplicate Access
backlog entries removed from `docs/backlog/` on 2026-11-23. They are non-normative and do not
replace current specifications, ADRs, evidence records, or active backlog items.

## Archive

- Generation: 0004
- Approximate period: 2026-10-27 through 2026-11-22
- Outcome: archived ten backlog files confirmed closed, resolved in code, absorbed/superseded by
  accepted ADRs or specs, or duplicated by a surviving backlog entry.
- Stopped or deferred:
  - Windows TPM and external RP DBSC verification remain in
    [DBSC verification experiments](../../../docs/backlog/2026-11-10-dbsc-verification-experiments.md).
  - Cross-repository browser logout recheck remains in
    [Base Org logout browser recheck](../../../docs/backlog/2026-11-21-base-org-logout-browser-recheck.md).
  - Local/RP OIDC signing key isolation remains in
    [OIDC signing key isolation](../../../docs/backlog/2026-11-18-security-review-oidc-key-isolation.md),
    and production AWS KMS signing remains deferred under
    [Cosmos JWT PS256 and AWS KMS ADR](../../../adr/cosmos-jwt-ps256-and-op-signing-in-aws-kms.md).
  - Auth sign-entry classification reconciliation remains in
    [Auth sign-entry classification](../../../docs/backlog/2026-11-21-auth-sign-entry-classification.md).
  - Historical Chronicle outbox replay verification remains in
    [Visa refresh reuse Chronicle identity](../../../docs/backlog/2026-11-21-op-refresh-reuse-chronicle-identity.md).
  - Remaining CSP `img-src`/`font-src` narrowing remains in
    [CSP wildcard backlog](../../../docs/backlog/2026-11-22-security-audit-csp-style-src-https-wildcard.md),
    and cross-surface CSRF parity remains in
    [CSRF protection rethink](../../../docs/backlog/2026-11-21-csrf-protection-rethink.md).
- Lasting results and current authority:
  - [Browser flow handle per tab ADR](../../../adr/browser-flow-handle-per-tab.md) (carries forward
    D-12 restart guidance from
    [browser-flow-state-cookies spec](../../../specs/browser-flow-state-cookies/spec.md))
  - [Cosmos JWT PS256 and AWS KMS ADR](../../../adr/cosmos-jwt-ps256-and-op-signing-in-aws-kms.md)
    and [Access PS256 migration work order](../../2026-11-13-access-ps256-migration-work-order.md)
  - [Visa DBSC handoff evidence](../../../evidence/2026-11-22-visa-dbsc-handoff-T4C8.md)
  - [OP Chronicle Governance references evidence](../../../evidence/2026-11-22-chronicle-identity-reference-7J4Q.md)
  - [Sign-flow regression evidence](../../../evidence/2026-11-21-sign-flow-regression-Z6T4.md)

| Working file                                                               | Archived file                                                                                                              | Closure reason                                                                                                                                              |
| -------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `docs/backlog/2026-10-27-sign-flow-safe-termination-and-restart.md`        | [2026-10-27-sign-flow-safe-termination-and-restart.md](2026-10-27-sign-flow-safe-termination-and-restart.md)               | Absorbed into `specs/browser-flow-state-cookies/spec.md` (D-12/AC-13) and carried forward in `adr/browser-flow-handle-per-tab.md` (decision 4)              |
| `docs/backlog/2026-11-08-jwt-key-handling-after-cosmos-split.md`           | [2026-11-08-jwt-key-handling-after-cosmos-split.md](2026-11-08-jwt-key-handling-after-cosmos-split.md)                     | Superseded by `plans/2026-11-13-access-ps256-migration-work-order.md` and `adr/cosmos-jwt-ps256-and-op-signing-in-aws-kms.md`                               |
| `docs/backlog/2026-11-18-security-review-dbsc-key-replacement.md`          | [2026-11-18-security-review-dbsc-key-replacement.md](2026-11-18-security-review-dbsc-key-replacement.md)                   | Resolved on 2026-11-22 (`already_bound`, HTTP 422); TPM checks tracked separately                                                                           |
| `docs/backlog/2026-11-20-app-sign-in-requirements-and-ingress.md`          | [2026-11-20-app-sign-in-requirements-and-ingress.md](2026-11-20-app-sign-in-requirements-and-ingress.md)                   | App sign-flow gap items 4 and 5 resolved                                                                                                                    |
| `docs/backlog/2026-11-20-app-sign-toggle-admission.md`                     | [2026-11-20-app-sign-toggle-admission.md](2026-11-20-app-sign-toggle-admission.md)                                         | Implemented, browser-verified, and succeeded by same-parent Visa switch                                                                                     |
| `docs/backlog/2026-11-21-auth-sign-entry-classification-verification.md`   | [2026-11-21-auth-sign-entry-classification-verification.md](2026-11-21-auth-sign-entry-classification-verification.md)     | Duplicate superseded by `docs/backlog/2026-11-21-auth-sign-entry-classification.md`                                                                         |
| `docs/backlog/2026-11-21-base-app-cross-method-registration-duplicates.md` | [2026-11-21-base-app-cross-method-registration-duplicates.md](2026-11-21-base-app-cross-method-registration-duplicates.md) | Closed by owner clarification; proposal withdrawn                                                                                                           |
| `docs/backlog/2026-11-21-visa-session-status-runtime-ownership.md`         | [2026-11-21-visa-session-status-runtime-ownership.md](2026-11-21-visa-session-status-runtime-ownership.md)                 | Implemented and verified in dedicated local processes; browser recheck tracked separately                                                                   |
| `docs/backlog/2026-11-22-op-chronicle-external-identity-reference.md`      | [2026-11-22-op-chronicle-external-identity-reference.md](2026-11-22-op-chronicle-external-identity-reference.md)           | Implemented and verified (`evidence/2026-11-22-chronicle-identity-reference-7J4Q.md`); outbox replay tracked separately                                     |
| `docs/backlog/2026-11-22-security-audit-csrf-and-xss-findings.md`          | [2026-11-22-security-audit-csrf-and-xss-findings.md](2026-11-22-security-audit-csrf-and-xss-findings.md)                   | Actionable findings (`CSRF-1`, `XSS-1`) remediated 2026-11-22; follow-ups tracked separately                                                                |
| `plans/backlog/configuration-to-settings-route-rename.md`                  | [configuration-to-settings-route-rename.md](configuration-to-settings-route-rename.md)                                     | Closed by the owner on 2026-11-25 as obsolete: written for the pre-split `Sign::*` surfaces, and Access already routes account settings under `/settings`.  |
| `docs/backlog/2026-11-10-access-centered-ceremony-layout.md`               | [2026-11-10-access-centered-ceremony-layout.md](2026-11-10-access-centered-ceremony-layout.md)                             | Superseded on 2026-11-27 by the phone-first design in `docs/backlog/2026-11-27-access-ceremony-design.md`; lasting rules carried there and into `DESIGN.md` |
| `docs/backlog/2026-11-20-access-responsive-ceremony-design.md`             | [2026-11-20-access-responsive-ceremony-design.md](2026-11-20-access-responsive-ceremony-design.md)                         | Superseded on 2026-11-27 by `docs/backlog/2026-11-27-access-ceremony-design.md`; the two-column desktop card is dropped                                     |
