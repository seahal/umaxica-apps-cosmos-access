# `RISK_ENFORCEMENT_DISABLED=true` kill-switch permitted in production

Status: open (Medium finding from 2026-11-22 security audit).
Baseline: `eda79a9a2e3899f47aab3b547fb4e4d00a38e496` plus working tree.

## Affected locations

- `config/initializers/risk_enforcement.rb:13-23`
- `app/services/sign_risk_emitter.rb:84-89`
- `app/services/sign_risk_enforcer.rb:69-74`

## Observation

Setting `ENV["RISK_ENFORCEMENT_DISABLED"] == "true"` forces both `SignRiskEmitter.feature_enabled?`
and `SignRiskEnforcer.feature_enabled?` to return `false`, even when `Rails.env.production?` is
true. At boot, `config/initializers/risk_enforcement.rb:15-21` logs a warning but allows the
process to start.

## Risk

A single misconfigured or lingering environment variable in production simultaneously disables:

- Automated refresh-token reuse revocation and step-up risk enforcement (`SignRiskEnforcer`).
- Durable security risk occurrence audit persistence (`ClientOccurrence` / `OperatorOccurrence` via
  `SignRiskEmitter`).

## Recommended remediation

- Fail closed at boot in production if `RISK_ENFORCEMENT_DISABLED=true` is set, or
- At minimum, decouple durable audit persistence (`SignRiskEmitter`) from automated revocation
  (`SignRiskEnforcer`) so security risk events are never silently dropped in production.
