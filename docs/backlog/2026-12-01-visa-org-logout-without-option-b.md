# Visa ORG RP-initiated logout Option B

Status: Implemented and database-verified on 2026-12-01. Integration tests passed in the combined
Visa regression group (197 runs, 2,850 assertions). A live browser check with an Operator account
remains a deployment-environment verification. Owner: Access (Visa ORG).
Related: [`2026-11-28-visa-op-session-invisible-on-cross-site-entry.md`](2026-11-28-visa-op-session-invisible-on-cross-site-entry.md),
[`2026-11-21-base-org-logout-browser-recheck.md`](2026-11-21-base-org-logout-browser-recheck.md),
[`2026-11-20-visa-logout-screens.md`](2026-11-20-visa-logout-screens.md),
`plans/backlog/2026-12-01-oidc-logout-unbound-and-cancel-disappearance.md`.

## Implementation

The shared Visa logout flow now stages APP and ORG protocol requests without requiring a visible
root, resolves access and refresh credentials read-only on GET, and binds authority only on the
CSRF-protected confirmation POST. ORG unbound confirmation includes registered-RP form target
checks. ORG confirmation, refusal, completion and invalid-request outcomes use ERB HTML with
explicit translation keys.

Regression coverage was added for cross-site hinted logout without cookies, unhinted logout with a
visible ORG root, and refresh-only GET read-only behavior in
`test/integration/visa_org_logout_option_b_test.rb`.

The accepted App Option B decision now applies to both Visa realms. Its documentation is reflected
in `adr/session-token-hardening-baseline.md`, `docs/security/logout-session-management.md` and
`docs/security/logout-sequence.md`.

## Verification

The PostgreSQL-backed integration tests for hinted, unhinted, cross-site, cookie-free and confirmation
POST flows passed. A live browser check with an Operator account (development Operator passkey)
should cover cross-site hinted and unhinted logout, cancel, and an expired access credential before
deployment.
