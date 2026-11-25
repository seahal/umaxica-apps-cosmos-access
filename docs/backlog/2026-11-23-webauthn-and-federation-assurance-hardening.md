# WebAuthn, Passkey, and External Federation Assurance Hardening (NIST SP 800-63-4)

Status: Open (recorded from read-only code audit on 2026-11-23).
Owner: Access (`auth`).
Baseline: `72009faeee9c67eb0c73d704cbfe77223377d6f9` plus working tree.
Standards: NIST SP 800-63B-4 (§5.1.7, §5.1.9, §5.2.8, §6.2.3), NIST SP 800-63C-4 (§6), W3C WebAuthn Level 3 (§7.1, §7.2).
Related: [`2026-11-18-webauthn-verifier-contracts.md`](2026-11-18-webauthn-verifier-contracts.md), [`2026-11-18-webauthn-challenge-consumption.md`](2026-11-18-webauthn-challenge-consumption.md), [`2026-11-18-webauthn-org-authentication-policy.md`](2026-11-18-webauthn-org-authentication-policy.md), [`2026-11-10-core-security-review-followups.md`](2026-11-10-core-security-review-followups.md).

## Scope

Consolidates WebAuthn registration/assertion verification gaps, AAL3 device-bound enforcement for Operators, sign-count clone handling, non-durable challenge replay surfaces, and Apple/Entra federation verification and revocation gaps.

## Findings

### 1. [High] Unverified Outer `id`/`rawId` Persisted During WebAuthn Registration + Unhandled 500 on Malformed Attestation
- **Locations**:
  - `app/services/webauthn/registration_verifier.rb:46-73`
  - `app/values/webauthn/authentication_context.rb:22-37`
  - `app/controllers/auth/app/base_app_telephone_registration_passkeys_controller.rb:57-60, 118-128`
  - `app/controllers/auth/app/settings_passkeys_controller.rb:129-133, 179-187`
- **Mechanism**: `webauthn` 3.5.1 verifies only `raw_id == decode(id)` and does not check `credential.raw_id == authenticator_data.attested_credential_data.credential_id`. `AuthenticationContext.from_credential` records untrusted `credential.id`, which both registration controllers sign into `crd` and persist as `cid` alongside the attested public key (completes WA-002). Additionally, `PublicKeyCredential#verify` raises raw `RuntimeError` (`"invalid type"` / `"invalid id"`) on malformed outer JSON, which is unrescued and produces HTTP 500.
- **Required fix**: Enforce constant-time byte equality between decoded outer `id`/`rawId` and attested `credential_id` (plus 1,023-byte boundary tests), derive `webauthn_id` from the attested credential ID, and validate/rescue outer JSON shape cleanly as `400`.

### 2. [High] Missing `BE=false` Device-Bound / Attestation Policy for Operators (`org`) & Unchecked `BE` Immutability on Assertion
- **Locations**:
  - `app/services/webauthn/registration_verifier.rb:19-39, 46-73`
  - `app/services/webauthn/assertion_verifier.rb:31-61`
  - `app/services/client_auth_passkey_authenticator.rb:129-170`
  - `app/services/oidc_authorization_code_redemption_service.rb:348-352`
- **Mechanism**:
  - `RegistrationVerifier` sets `ATTESTATION = "none"` for both `app` and `org` and never rejects synced/exportable (`backup_eligible == true`) passkeys for Operators; `org` tokens are hardcoded to `aal2` with no AAL3 hardware-bound path.
  - During assertion, `AssertionVerifier.verify!` uses stored `backup_eligible` only to disable `sign_count` checks and never verifies W3C WebAuthn L3 §7.2 step 17 (`authentication.backup_eligible == stored_backup_eligible`), nor does `commit_assertion` report `backup_eligible`/`backup_state` to Governance.
- **Required fix**: Enforce `BE` immutability on every assertion (rejecting any credential whose `BE` bit changed since registration), transmit `BE`/`BS` evidence to Governance, and align Operator AAL3 device-bound policy with `2026-11-18-webauthn-org-authentication-policy.md`.

### 3. [High] Apple Server-to-Server Revocation Webhook Discards Verified Events and Always Returns 503
- **Locations**:
  - `app/controllers/auth/app/apple/notifications_controller.rb:50-52`
  - `app/adapters/external_authentication/apple_notification_verifier.rb:12, 56-62, 82-95`
- **Mechanism**: `NotificationsController#create` verifies the Apple S2S JWT (`consent-revoked`, `account-delete`, `email-disabled`), discards the `VerifiedAppleNotification`, and unconditionally returns `503`. `AppleNotificationVerifier` parses `jti` without replay tracking, sets `verify_expiration: false`, and allows `MAXIMUM_AGE = 24.hours`.
- **Required fix**: Persist/consume `jti` for replay protection, forward or enqueue verified Apple revocation/account-delete notifications to Governance and OP session revocation, and return `200`/`204` once durably accepted.

### 4. [Medium] WebAuthn Sign-Count Rollback (Clone Signal) Swallowed Silently
- **Locations**:
  - `app/services/client_auth_passkey_authenticator.rb:64-68, 85-87`
  - `app/services/webauthn/assertion_verifier.rb:40-48`
- **Mechanism**: `WebAuthn::SignCountVerificationError` on a non-backup-eligible (`BE=false`) hardware key is caught by a generic `rescue WebAuthn::Error` and mapped to `invalid("assertion_rejected")` without alerting Governance, recording a risk event, or flagging the credential as potentially cloned.
- **Required fix**: Catch `WebAuthn::SignCountVerificationError` explicitly, emit a durable risk/audit event, and notify Governance to freeze/flag the credential.

### 5. [Medium] Non-Durable Cookie-Store Replay Surface in `ChallengeStore` & Oversized Server Challenge TTL
- **Locations**:
  - `app/services/webauthn/challenge_store.rb:15, 66-113`
  - `app/controllers/concerns/passkey_ceremony_context.rb:91-115`
  - `app/values/webauthn/relying_party_config.rb:48`
- **Mechanism**: Non-FAPI methods `ChallengeStore#consume!` and `#consume_with_actor!` (and `PasskeyCeremonyContext`) still rely solely on `:cookie_store` deletion, which is replayable with an older cookie snapshot. Server `TTL` is `10.minutes` while client timeout is `2.minutes` (`120_000` ms).
- **Required fix**: Remove or migrate non-durable cookie-store challenge consumption to PostgreSQL-backed single-use consumption across all ceremonies (coordinated with `2026-11-18-webauthn-challenge-consumption.md`), and tighten server TTL to match the ceremony window.

### 6. [Medium] Apple OIDC `iat` Age / Nonce Comparison & Entra ID `amr`/`acr` Validation Gaps
- **Locations**:
  - `lib/base_app_apple_registration_oauth.rb:13-33`
  - `lib/settings_social_link_oauth.rb:17-27`
  - `lib/external_authentication_infrastructure_omniauth_apple_nonce_enforcement.rb:4-20`
  - `app/lib/external_sign_in/providers/entra_id.rb:48-68, 129-138`
- **Mechanism**:
  - `omniauth-apple` 1.4.0 checks only `iat <= now` (no `MAX_TOKEN_AGE = 10.minutes` bound as Google/Entra enforce), compares `nonce` with `==` instead of `secure_compare`, retains raw `id_token` in `extra.raw_info`, and the base `OmniAuth::Strategies::Apple` lacks `[:RS256]` pinning (mitigated on active subclasses only).
  - `ExternalSignIn::Providers::EntraId` does not inspect `amr` or `acr` claims to confirm IdP MFA / phishing-resistant assurance.
- **Required fix**: Enforce `MAX_TOKEN_AGE`, constant-time `nonce` verification, and base `[:RS256]` pinning on Apple OIDC (stripping raw `id_token` from `extra.raw_info`), and define/enforce expected Entra ID `amr`/`acr` policy for Operator federation.

## Acceptance Criteria

- Registration rejects mismatched outer `id`/`rawId` vs attested `credentialId` and returns `400` on malformed outer attestation JSON (tested at 1,022 / 1,023 / 1,024-byte boundaries).
- Assertion rejects `backup_eligible` changes and explicitly handles `WebAuthn::SignCountVerificationError` with durable risk/Governance reporting.
- No live or dormant ceremony relies on cookie-only WebAuthn challenge consumption.
- Apple S2S webhook tracks `jti` replay and durably propagates `consent-revoked`/`account-delete` events instead of discarding them with 503.
- Apple OIDC enforces `MAX_TOKEN_AGE` and constant-time nonce checks; Entra ID enforces configured `amr`/`acr` requirements.
