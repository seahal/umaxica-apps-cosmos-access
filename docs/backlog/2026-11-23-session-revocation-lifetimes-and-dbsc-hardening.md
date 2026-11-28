# Session Lifetimes, Revocation Propagation (Epoch), Step-Up Freshness, and DBSC Hardening

Status: Open (recorded from read-only code audit on 2026-11-23). Owner: Access (`visa`, `auth`) with
Governance coordination for revocation/epoch and lifetime policy. Baseline:
`72009faeee9c67eb0c73d704cbfe77223377d6f9` plus working tree. Standards: NIST SP 800-63B-4 (§4.2.3,
§7.1, §7.2, §7.3), OIDC Core 1.0 (§3.1.2.1 `max_age`), W3C DBSC Draft. Related:
[`2026-10-26-credential-version-recheck-at-root-issuance.md`](2026-10-26-credential-version-recheck-at-root-issuance.md),
[`2026-10-26-step-up-evidence-binding-and-atomicity.md`](2026-10-26-step-up-evidence-binding-and-atomicity.md),
[`2026-11-21-host-cookie-prefix-production-parity.md`](2026-11-21-host-cookie-prefix-production-parity.md),
[`2026-11-22-security-audit-org-session-limit-race.md`](2026-11-22-security-audit-org-session-limit-race.md),
[`2026-11-22-visa-op-browser-session-policy.md`](2026-11-22-visa-op-browser-session-policy.md).

Amendment 2026-11-23: the Governance push receiver and writer were removed; no pull replacement is
implemented. The APP finalizer's retained-receipt check remains, so future pull work must cover both
initial and pending-resolution finalization. Existing receipt tables and records are retained.

## Scope

Consolidates session lifetime bounds, revocation/epoch propagation gaps (especially for `org` and
in-flight sign-ins), `oidc_max_age` and step-up resource binding, and DBSC proof/endpoint hardening.

## Findings

### 1. [High] `EpochCutoff` Is Write-Only; `authentication_epoch` Is Bypassed for `org`

- **Locations**:
  - `app/operations/visa_app_oidc_authorization_result_finalizer.rb:133, 181-206, 234-240`
  - `app/operations/op_authority_stop_committer.rb:259, 310-314`
  - `app/resolvers/op_browser_session_resolver.rb:31-53`
  - `app/services/base_fapi_silent_authorization.rb:66-82`
  - `app/services/base_step_up_authorization.rb:50`,
    `app/operations/base_step_up_code_issuer.rb:63`,
    `app/services/client_auth_passkey_authenticator.rb:73`,
    `app/services/base_auth_admission_coordinator.rb:1487`,
    `app/services/oidc_authorization_code_redemption_service.rb:458`
  - `app/services/sign_risk_enforcer.rb:22-33`
- **Mechanism**:
  - `OidcAuthorizationResultFinalizer#find_pending_resolution!` checks
    `OpAppGovernanceRevocationReceipt` to reject authentications older than an `all_sessions` stop,
    but `finish_initial!` does not check it. The push writer that could create new Governance
    receipts was removed on 2026-11-23; the check remains for existing receipt records and future
    pull work.
  - `OpAuthorityStopCommitter` writes `OpAppAuthorityStopEpochCutoff` /
    `OpOrgAuthorityStopEpochCutoff`, but **zero readers exist anywhere in `app/`**
    (`OpBrowserSessionResolver` never consults epoch cutoffs).
  - Five enforcement paths explicitly skip `authentication_epoch` equality for `org`;
    `BaseFapiSilentAuthorization#usable_root?` (`prompt=none`) never checks Governance epoch or
    account standing.
  - `OpAuthorityStopCommitter#lock_root_chain:312-313` excludes grants tied to earlier rotated roots
    of the same `device_session` when `cause == "rp_initiated_logout"`, leaving pre-rotation grants
    alive on RP-initiated logout.
  - `SignRiskEnforcer.stop_principal_roots!` loops `stop_root` instead of `stop_principal`,
    recording no `EpochCutoff`.
- **Required fix**: Enforce `EpochCutoff` checks on `OpBrowserSessionResolver` and `prompt=none`;
  remove `org` `authentication_epoch` exemptions; revoke all device-session grants on
  `rp_initiated_logout`; use `stop_principal` in `SignRiskEnforcer`. When the browser-carried
  Governance pull is implemented, bind its subject lock and all-session check across both initial
  and pending-resolution finalization.

### 2. [High] Session Idle & Absolute Lifetimes Exceed NIST SP 800-63B-4 Bounds (Owner Policy Decision Needed)

- **Locations**:
  - `app/values/security_token_lifetimes.rb:30-31, 39-40`
  - `app/models/concerns/refresh_tokenable.rb:12, 278, 373-381`
  - `app/models/operator_token.rb:148, 214-220`
- **Mechanism**:
  - `CLIENT_IDLE_TTL = 8.hours` exceeds NIST SP 800-63B-4 AAL2 inactivity maximum (2 hours) by 4×.
  - `CLIENT_REFRESH_TOKEN_TTL = 30.days` (`absolute_session_expiry` = 720h) exceeds NIST SP
    800-63B-4 AAL2 periodic reauthentication maximum (12 hours) by 60×.
  - `OPERATOR_IDLE_TTL = 30.minutes` exceeds NIST SP 800-63B-4 AAL3 inactivity maximum (15 minutes)
    by 2× (`OPERATOR_REFRESH_TOKEN_TTL = 8.hours` is within 12h).
- **Required decision & fix**: Decide whether to tighten `app` and `org` lifetimes to NIST SP
  800-63B-4 AAL2/AAL3 limits or explicitly document a risk-accepted departure for Customer sessions
  (aligning with `2026-11-22-visa-op-browser-session-policy.md`).

### 3. [Medium] `oidc_max_age` Not Enforced on Step-Up or Interactive Sign-In; Step-Up Not Bound to Target Operation/Resource

- **Locations**:
  - `app/services/base_step_up_authorization.rb:23-26`
  - `app/operations/base_step_up_code_issuer.rb:59-86`
  - `app/services/oidc_authorization_code_redemption_service.rb:201-232`
  - `app/operations/visa_app_oidc_authorization_result_finalizer.rb:153-281`
- **Mechanism**:
  - `oidc_max_age` is enforced only in `BaseFapiSilentAuthorization` (`prompt=none`). Because
    `StepUpCeremonyTransactionable::DEFAULT_TTL` and `RESOLUTION_TTL` are `15.minutes`, step-up or
    interactive flows with session resolution can finish and emit an ID token whose `auth_time`
    violates a stricter RP `max_age`.
  - `BaseStepUpAuthorization` hardcodes `required_scope: "oidc_authorization"`, `resource_ref: nil`,
    `user_verification_required: false`, and `phishing_resistant_required: false`.
- **Required fix**: Enforce `auth_time + oidc_max_age >= now` at finalization/code issuance for
  interactive and step-up flows, and wire per-operation scope/resource binding and authenticator
  assurance requirements for sensitive step-up operations.

### 4. [Medium] DBSC Proof Verification & Endpoint Edge Cases

- **Locations**:
  - `app/lib/dbsc_proof_verifier.rb:71-89`
  - `app/services/dbsc_registration_service.rb:45-58`
  - `app/services/dbsc_verification_service.rb:25`
  - `app/controllers/concerns/sign_dbsc_registration_endpoint.rb:18-31, 69-81, 125-126, 163-174`
- **Mechanism**:
  - `DbscProofVerifier#validate_claims` makes `iat` optional (`if payload.key?("iat")`), allowing
    proofs without `iat` to bypass freshness checks, and skips `aud` validation when
    `expected_audience` is omitted.
  - `DbscRegistrationService#register` persists raw client-supplied `header["jwk"]` directly into
    `dbsc_public_key` without filtering to an explicit public-field allowlist or rejecting private
    key parameters (`d`, `p`, `q`, etc.).
  - `SignDbscRegistrationEndpoint` checks `active_status?` and `device.usable?` without checking
    `idle_ttl_for`, allowing idle-expired sessions to register DBSC or mint new DBSC cookies.
  - `DbscProofVerifier:86`, `DbscVerificationService:25`, and `SignDbscRegistrationEndpoint:126`
    compare challenges/session IDs with `==` instead of `secure_compare`.
  - `dbsc_cookie_attributes_string:170` gates `Secure` on `Rails.env.production?` instead of
    `JitSessionCookieConfig.force_secure?`.
- **Required fix**: Require `iat` and `expected_audience` in DBSC proofs, normalize/allowlist public
  JWK fields and reject private fields on registration, enforce `idle_ttl_for` on DBSC endpoints,
  use `secure_compare`, and derive `Secure` from the unified cookie security predicate.

## Acceptance Criteria

- Concurrent sign-in (App and Org, below or at session limit) vs Governance `all_sessions` stop
  cannot mint a surviving root or grant; `EpochCutoff` is enforced on browser session resolution and
  `prompt=none`; `org` enforces `authentication_epoch`.
- RP-initiated logout stops all grants across rotated roots of the same `device_session`.
- Step-up and interactive finalization enforce `oidc_max_age`; step-up policy records/binds target
  scope/assurance.
- DBSC rejects proofs missing `iat`, rejects JWKs with private/unexpected fields, refuses
  idle-expired sessions, uses `secure_compare`, and matches `JitSessionCookieConfig.force_secure?`.
