# OAuth 2.1 / FAPI 2.0 Token Grant, Refresh, PAR, and Code Lifecycle Hardening

Status: Open (recorded from read-only code audit on 2026-11-23). Owner: Access (`visa`). Baseline:
`72009faeee9c67eb0c73d704cbfe77223377d6f9` plus working tree. Standards: FAPI 2.0 Security Profile
(§5.3.2.2), OAuth 2.1 (draft §4.1.2, §4.3.1, §6, §7.5.1), RFC 6749 (§4.1.2, §6, §10.5), RFC 9126
(§2.2, §4), RFC 9449 (§5), RFC 9068 (§2.2), RFC 9700 (§4.14.2), NIST SP 800-63B-4 (§7.1). Related:
[`2026-11-21-op-refresh-reuse-chronicle-identity.md`](2026-11-21-op-refresh-reuse-chronicle-identity.md),
[`2026-11-23-oidc-endpoint-conformance-and-dpop-hardening.md`](2026-11-23-oidc-endpoint-conformance-and-dpop-hardening.md).

## Scope

Consolidates lifecycle, replay-revocation, and sender-constraint defects across browser refresh
rotation, OAuth refresh-token grants, authorization code redemption, PAR `request_uri` consumption,
and access-token `jti` uniqueness.

## Findings

### 1. [Critical] Browser Refresh-Token Replay Detection Bypassed by Precondition Ordering

- **Locations**:
  - `app/operations/auth_refresh_token_issuer.rb:68-87, 109-129`
  - `app/controllers/concerns/op_browser_session_request.rb:136-165, 198-236`
  - `app/models/concerns/refresh_tokenable.rb:130-148, 239-244`
- **Mechanism**: `@precondition&.call(token)` (`verify_browser_refresh!(token)`) runs at line 74
  **before** `@token_class.rotate_refresh!` checks for token replay (`status == :replay`). When a
  legitimate rotation moves `T1 -> T2`, `T1.dbsc_session_id` is cleared and `dbsc_credential`
  transfers to `T2`. Replaying stolen `T1` (on a DBSC-bound session, DPoP-bound token without DPoP,
  or aged-out `T1` past `idle_ttl`) raises `RefreshRefused.new(T1)` before replay detection runs.
  `OpBrowserSessionRequest#refresh_access_token` rescues `RefreshRefused` and calls
  `stop_root(root: T1)` on the already-rotated token only — leaving active replacement root `T2` and
  `device_session` unrevoked and suppressing `refresh_reuse_detected` risk scoring.
- **Required fix**: Check replay state (`rotated_at` / already rotated) before binding/idle
  preconditions so replaying any rotated token immediately revokes the entire `device_session` /
  active successor root and emits `refresh_reuse_detected`.

### 2. [High] OAuth Refresh-Token Grant Lacks Rotation, Reuse Detection, `dpop_jkt` Binding, DPoP Nonce, and `scope` Validation

- **Locations**:
  - `app/operations/oidc_refresh_token_issuer.rb:75-112`
  - `app/models/concerns/rp_session.rb:104-128, 146-151`
  - `app/services/oidc_token_exchange_coordinator.rb:52-59, 98-151, 244-256, 308-331`
  - `app/controllers/concerns/base_oauth_token_endpoint.rb:34-50`
- **Mechanism**:
  - `RpSession#rotate_refresh_token!` and `#previous_refresh_token_digest_matches?` exist but are
    never called; `OidcRefreshTokenIssuer#issue_locked!` returns the same `@refresh_token`
    indefinitely.
  - `OidcTokenExchangeCoordinator#exchange_refresh_token!` never compares the incoming DPoP proof
    `jkt` against `usage.dpop_jkt` persisted on `OpAppGrant`/`OpOrgGrant`, allowing any arbitrary
    DPoP keypair to mint new DPoP-bound access tokens; `validate_refresh_dpop_proof` omits
    `require_nonce: true` (`Result#dpop_nonce` is hardcoded `nil` at line 11).
  - `BaseOauthTokenEndpoint#token_exchange_arguments` ignores `params[:scope]` (does not reject
    scope escalation with `invalid_scope` or honor scope downscoping).
  - Refresh exchange does not rescue `ActiveRecord::ActiveRecordError` / `PG::Error` into
    `503 temporarily_unavailable` (unlike PAR, code redemption, introspection, revocation, and
    userinfo).
- **Required fix**: Enforce grant `dpop_jkt` match (constant-time), enforce DPoP nonce if required
  by policy, wire `rotate_refresh_token!` + reuse-detection grant revocation, validate requested
  `scope` as a subset of the original grant scope (`invalid_scope` on escalation), and rescue DB
  failures cleanly.

### 3. [High] Authorization Code Replay Does Not Revoke Previously Issued Grants/Tokens

- **Locations**:
  - `app/services/oidc_authorization_code_redemption_service.rb:155-171, 299-316`
  - `app/models/concerns/oidc_authorization_transactionable.rb:352-361`
- **Mechanism**: When an already-redeemed authorization code is replayed
  (`authorization_grant_redeemed_at` non-nil), `redeem_locked` returns `400 invalid_grant` without
  revoking the `OpAppGrant`/`OpOrgGrant` previously issued from that code.
- **Required fix**: On code replay detection, revoke the grant/session family created from that
  authorization transaction (RFC 6749 §4.1.2 / OAuth 2.1 §4.1.2) and record an audit/risk event.

### 4. [High] PAR `request_uri` Is Replayable and Persists Plaintext Authorization Codes for `prompt=none`

- **Locations**:
  - `app/consumers/base_pushed_authorization_consumer.rb:59-61, 83-85, 94-101, 164-174`
  - `app/services/base_fapi_silent_authorization.rb:46, 99-104`
  - `app/models/client_oidc_par_receipt.rb:3-24`, `app/models/operator_oidc_par_receipt.rb:3-24`
- **Mechanism**: For `prompt=none`, `finish_consumption!` writes the callback URL containing the raw
  plaintext authorization `code` unencrypted into `*_oidc_par_receipts.original_location` for 60s.
  Repeated `GET /oauth/authorize?client_id=...&request_uri=...` hits from the same browser re-serve
  `original_location` until `expires_at` without checking whether the transaction is already
  `consumed` or `canceled`.
- **Required fix**: Enforce single-use `request_uri` consumption (refuse replays after
  terminal/consumed/canceled state) and stop persisting plaintext authorization codes in receipt
  tables.

### 5. [Medium] Refreshed and Step-Up Access Tokens Reuse the Same `jti`

- **Locations**:
  - `app/services/oidc_token_exchange_coordinator.rb:267-269, 316`
  - `app/services/oidc_authorization_code_redemption_service.rb:240, 408, 428`
- **Mechanism**: `OpAppGrant`/`OpOrgGrant` generates one `oidc_jti` at grant creation and reuses it
  across every refreshed and step-up access token over the full grant lifetime, violating RFC 9068
  §2.2 (`jti` must uniquely identify each JWT).
- **Required fix**: Generate a fresh `jti` per minted access token (while retaining grant/session
  linkage for revocation/introspection).

### 6. [Low] Same-Tick Timestamp Edge Case on Code Redemption

- **Location**: `app/services/oidc_authorization_code_redemption_service.rb:319`
- **Mechanism**: Strict `code_row.issued_at < now` rejects valid redemptions occurring within the
  same DB timestamp tick; should use `<=`.

## Acceptance Criteria

- Replaying a rotated browser refresh token (`T1`) with missing/mismatched DBSC, missing DPoP, or
  past idle TTL revokes active `T2` and `device_session` and emits `refresh_reuse_detected`.
- OAuth refresh exchange verifies `dpop_jkt` against the grant, rotates refresh tokens with reuse
  revocation, rejects scope escalation with `invalid_scope`, and returns
  `503 temporarily_unavailable` on DB outage.
- Replaying a redeemed authorization code revokes the previously issued `OpAppGrant`/`OpOrgGrant`
  and returns `400 invalid_grant`.
- `request_uri` cannot be replayed after consumption/cancellation and no plaintext authorization
  code is stored in `*_oidc_par_receipts`.
- Every refreshed or step-up access token carries a distinct `jti`.
