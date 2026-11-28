# Security audit coverage — 2026-11-27

- ID: `SEC-2026-11-27-000`
- Status: In progress
- Target commit: `6a891335bb1d9c5b153b29738006c14f45844dce` plus the pre-existing working-tree
  changes
- Evaluation baseline: OWASP ASVS 5.0.0 Level 2, with applicable Level 3 requirements for
  authentication, authorization, cryptographic key management, and privileged functions

## Purpose and limits

This record covers a static security design and source-code audit of Access. It does not assert full
standards compliance, production security, or the absence of vulnerabilities. The working tree
already contained extensive tracked and untracked changes before this audit; evidence in each
finding identifies current paths and line numbers, while the commit above identifies the underlying
Git revision.

The audit uses source tracing across routes, controllers, services, models, configuration, accepted
ADRs and open specifications, current documentation, tests, and existing backlog records. Automated
output is only a review aid. No production or external-service probing, exploit reproduction, load
testing, credential access, dependency update, implementation change, or Git mutation is authorized
or performed. Dynamic behavior, deployed edge policy, cloud control-plane state, secret contents,
and provider settings remain unverified unless source evidence explicitly establishes them.

## Primary references

- [OWASP ASVS 5.0.0](https://github.com/OWASP/ASVS/releases/tag/v5.0.0_release), tag
  `v5.0.0_release`, source commit `5cf9b032440be53ce345ab3c130fda46ba1ce7a2`. The release's
  `OWASP_Application_Security_Verification_Standard_5.0.0_en.flat.json` asset is the source for
  every ASVS requirement identifier cited by this audit. On 2026-11-27, the ASVS project's `latest`
  release explicitly identified itself as Bleeding Edge and identified `v5.0.0_release` as the
  latest stable release; Bleeding Edge was not used as the audit baseline.
- [OWASP Web Security Testing Guide 4.2](https://owasp.org/www-project-web-security-testing-guide/v42/).
  Only source-review analogues are in scope; WSTG dynamic test completion is not claimed.
- [OWASP API Security Top 10 2023](https://owasp.org/API-Security/editions/2023/en/0x11-t10/).
- NIST SP 800-63-4, SP 800-63A-4, SP 800-63B-4, and SP 800-63C-4, final, July 2025:
  [umbrella volume](https://csrc.nist.gov/pubs/sp/800/63/4/final),
  [identity proofing](https://csrc.nist.gov/pubs/sp/800/63/a/4/final),
  [authentication](https://csrc.nist.gov/pubs/sp/800/63/b/4/final), and
  [federation](https://csrc.nist.gov/pubs/sp/800/63/c/4/final).
- [NIST SP 800-53 Rev. 5](https://csrc.nist.gov/pubs/sp/800/53/r5/upd1/final), including the
  2020-12-10 update. Only source-observable technical controls are assessed; organizational,
  personnel, physical, and deployed control effectiveness require separate evidence.
- [NIST SP 800-207](https://csrc.nist.gov/pubs/sp/800/207/final), August 2020.
- [NIST SP 800-218](https://csrc.nist.gov/pubs/sp/800/218/final), SSDF 1.1, February 2022.
- [RFC 8725](https://www.rfc-editor.org/rfc/rfc8725), JWT Best Current Practices.
- [RFC 9700](https://www.rfc-editor.org/rfc/rfc9700), OAuth 2.0 Security Best Current Practice.
- [MITRE CWE](https://cwe.mitre.org/), using only individually verified entries.
- [CVSS 4.0 Specification Document 1.2](https://www.first.org/cvss/v4.0/specification-document).
  Severity is contextual and separate from confidence; no CVSS score is claimed without a vector and
  reproducible calculation.
- [Ruby on Rails Security Guide](https://guides.rubyonrails.org/security.html), consulted
  2026-11-27. The application identifies its Rails dependency as a pre-release, so framework-source
  behavior still requires version-specific confirmation where relevant.

The repository's [authentication assurance policy](../security/authentication-assurance-levels.md)
explicitly says that its AAL vocabulary is NIST-inspired rather than a strict NIST conformance
claim, and reserves AAL3 for future operational control. NIST and ASVS differences are therefore
classified as requirement gaps or explicit product-risk decisions where appropriate, not
automatically as exploitable vulnerabilities.

## Area checklist

The following table is the audit's resume point. “Reviewed” means the listed static scope was
examined; it does not mean every requirement was satisfied or every file was executed.

| Area                                     | Status      | Static review focus                                                                | Remaining verification boundary                                                  |
| ---------------------------------------- | ----------- | ---------------------------------------------------------------------------------- | -------------------------------------------------------------------------------- |
| 1. Attack Surface                        | In progress | Host and route inventories, public entrypoint classification, mounted tools        | Deployed route/edge parity and actual Internet reachability                      |
| 2. Trust Boundary                        | In progress | Auth/Visa, App/Org, browser/server, RP/OP, Governance and operator-tool boundaries | External service implementations and deployed trust configuration                |
| 3. Authentication                        | In progress | Secret, OTP, social, WebAuthn, MFA/step-up and admission paths                     | Live provider behavior, conformance runs and authenticator matrix                |
| 4. Authorization                         | In progress | Function/object/field decisions, grant/device/root ownership and policy defaults   | Cross-service policy state and deployed administrative roles                     |
| 5. Session Management                    | In progress | Issuance, rotation, expiry, revocation, concurrency, logout and browser binding    | Production cookie attributes, stored session state and race reproduction         |
| 6. Token Security                        | In progress | JWT/JWS validation, audience/type/expiry, refresh/code replay, DPoP and DBSC       | Interoperability, adversarial protocol runs and key rollover behavior            |
| 7. Cryptography and Key Management       | In progress | Key ownership/isolation, algorithms, encryption, randomness and lifecycle          | Secret contents, HSM/KMS policy, deployed key inventory and rotation evidence    |
| 8. Identity Lifecycle                    | In progress | Enrollment, contact verification, authenticator binding/recovery and disablement   | Identity-proofing assurance targets and external account lifecycle               |
| 9. Data Isolation                        | In progress | Realm, subject, tenant, grant, device and host scoping                             | Database contents, RLS/privileges and cross-service datasets                     |
| 10. Input Validation                     | In progress | Parameter sources, redirects, outbound requests, serialization and output contexts | Parser/edge differentials and fuzzing                                            |
| 11. Browser Security                     | In progress | CSP, CORS, CSRF, cookies, cache, framing, referrer and ES modules                  | Browser response-header matrix and deployed CDN behavior                         |
| 12. Business Logic                       | In progress | Ceremony sequencing, transaction binding, replay, partial failure and abuse cases  | End-to-end enabled-flow execution and concurrency tests                          |
| 13. Availability and Resource Management | In progress | Rate limits, payload bounds, timeouts, retries, outbound fetches and job limits    | Load testing, quotas, edge limits and dependency-failure exercises               |
| 14. Privacy and Audit Logging            | In progress | Secret redaction, telemetry, security events, audit persistence and error handling | Retained logs, exporter pipelines, access control and retention                  |
| 15. Infrastructure Security              | In progress | Environment separation, containers, listeners, Terraform and development exposure  | Cloud accounts, DNS/CDN/WAF, IAM, images and deployed host configuration         |
| 16. Software Supply Chain Security       | In progress | Lockfiles, dependency sources, CI audits, build provenance and toolchain setup     | Current advisory databases, artifact provenance and external repository settings |

## Verification performed

- `bundle exec brakeman --no-pager --quiet --format text`: completed on the stated working tree with
  Brakeman 8.1.1; 128 controllers, 326 models, and 46 templates were reported, with zero scan errors
  and zero warnings. This is not evidence that custom authentication, authorization, workflow,
  deployment, or concurrency controls are safe.
- Existing tests are being read as design evidence. They have not been executed by this audit, and
  test names are not represented as passing results.

## Applicability boundaries

The final coverage record will distinguish requirements that are not applicable because the
corresponding feature is absent from requirements that merely remain unverified. An absent feature
will not be inferred from one missing route alone; routing, framework selection, code, and
documentation will be cross-checked.

## Findings and recommended order

Pending completion of the area reviews and deduplication against the existing backlog.
