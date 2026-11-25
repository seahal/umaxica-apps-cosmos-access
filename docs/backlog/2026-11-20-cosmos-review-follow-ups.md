# Cosmos review follow-ups

## 2026-11-20 review follow-up

Static review of `79d4cc443aa8e1c771372bacd4fa5cc2ee91be9c` with local changes. Deployment reachability, runtime exploitation and remediation were unverified.

### Production boot guard

Release blocker. The audited application raises during Rails production boot because a database provider has not been configured. Complete production database provisioning and verify boot. [application.rb](../../config/application.rb).

## Updates to existing backlog entries

- [Secret sign-in budget ordering](2026-10-22-login-rate-limit-guarantees.md#2026-11-20-review-follow-up)
- [DBSC key replacement](../../plans/archive/0004-closed-backlog-2026-11/2026-11-18-security-review-dbsc-key-replacement.md#2026-11-20-review-follow-up) (resolved 2026-11-22, archived)
- [Tracked development key defaults](2026-11-18-security-review-diagnostics-and-secrets.md#2026-11-20-review-follow-up)
- [OIDC signing key isolation](2026-11-18-security-review-oidc-key-isolation.md#2026-11-20-review-follow-up)
