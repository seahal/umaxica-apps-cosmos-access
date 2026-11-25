# Access security review, 18 November 2026

Remediation decisions are deferred for owner review. Start with the first three entries for
device binding, signing authority and session lifetime. Each entry records the affected boundary,
the evidence, the conditions needed for impact and what would settle the open question.

| Review separately | What the audit established |
| --- | --- |
| [DBSC device key replacement](../../plans/archive/0004-closed-backlog-2026-11/2026-11-18-security-review-dbsc-key-replacement.md) (resolved 2026-11-22, archived) | Registration can overwrite a bound key without proof from the old key. A valid existing session and challenge are prerequisites. |
| [OIDC signing key isolation](2026-11-18-security-review-oidc-key-isolation.md) | Development and test shared Visa App trust settings in the observed worktree. Access also requires private keys belonging to multiple relying parties (RPs). |
| [Session lifetime and revocation](2026-11-18-security-review-session-expiry-and-revocation.md) | A staff token can inherit the customer lifetime. Root and grant revocation have different effects. The superseded Governance push route still exists. |
| [Authentication, authorization and public routes](2026-11-18-security-review-authentication-and-authorization.md) | Most credential ceremonies refuse service. Selected live operations bind authority to a realm, subject, device or registered client. This entry inventories the public and gated surfaces. |
| [Request and resource limits](2026-11-18-security-review-request-budgets.md) | Signature-key fetches, limiter outages, CSP logging and readiness checks have different enforcement points. Provider and edge budgets were outside the observations. |
| [Input handling and outbound requests](2026-11-18-security-review-input-handling.md) | Public-address enforcement differs by HTTP caller. The reviewed application paths yielded no confirmed injection, arbitrary file access or user-selected internal destination. |
| [Development and deployment exposure](2026-11-18-security-review-development-exposure.md) | The local listeners were on loopback and a tunnel container was running. Detailed development errors, remote access policy and asset publishing need separate exposure judgments. |
| [Diagnostics and secret handling](2026-11-18-security-review-diagnostics-and-secrets.md) | Tracked development settings, historical disclosures, diagnostic filters and retained CI artifacts have different readers and consequences. |
| [Dependencies, build and CI](2026-11-18-security-review-dependencies.md) | Bun reported a build-tool advisory. The Ruby audit has a known blind spot for Git pins. Reachability and toolchain observations are recorded separately from scanner severity. |

## Audit baseline

The reviewed revision was `e8e0f8e1f2245ee9dc5a2cc777374b8623db78f8` plus the working tree.
Uncommitted changes included `Gemfile.lock`, `bun.lock`, `package.json`, `compose.yaml` and
the development port document. Six pending WebAuthn backlog notes were also present. In
particular, the dependency and tunnel observations describe that working tree. These notes
preserve the audit performed at that revision, even where branches or deployments later change.
The reference standard was OWASP ASVS 5.0.0, tag `v5.0.0_release`, commit
`5cf9b032440be53ce345ab3c130fda46ba1ce7a2`. [OWASP release](https://github.com/OWASP/ASVS/releases/tag/v5.0.0_release).

The review used source tracing, development route and middleware inspection, local socket and
container listings, public configuration comparisons across two Rails environments, existing
tests and dependency tools. No production or staging request, load test, exploit reproduction,
live mail or SMS delivery was part of the audit. Cloudflare policy, provider quotas, existing
staff-session rows, remote RP state and retained diagnostic contents were unverified.

## Existing tests exercised

| Scope | Result at the audit baseline |
| --- | --- |
| Auth ceremony refusal, unavailable Visa endpoints, access-token authentication and JWT rejection | 17 tests, 550 assertions |
| OP browser session and DBSC, Governance revocation commands, OIDC client registry, current-device logout and OIDC endpoint rate limits | 86 tests, 1,145 assertions |

The 103 tests completed with 1,695 assertions and zero failures, errors or skips. These suites cover
existing behavior. For example, rejection of a wrong key during ordinary DBSC refresh does
not exercise replacement of a previously registered key. [Browser session tests](../../test/controllers/op_browser_session_request_test.rb)
and [token authentication tests](../../test/services/oidc_access_token_authenticator_test.rb).
