# Visa App OIDC Security Boundary Follow-ups

Status: implemented and covered by local Rails regression tests on 2026-11-25.
All three findings (cross-realm assertion/JTI ordering, optional back-channel URI on code replay,
and UserInfo HTTP 401 `WWW-Authenticate: DPoP error="invalid_token"` for wrong authorization
schemes) are covered locally. The official suite has not been run yet.

## Goal

Close three concrete boundary and revocation edge cases found in code review while preserving
the existing binding, replay, concurrency, and log-redaction guarantees.

## Findings identified on 2026-11-24

1. **Cross-realm check occurs after `client_assertion` verification and `jti` consumption**
   - Code: `app/services/oidc_token_exchange_coordinator.rb:98-107`.
   - Risk: If an App client sends a valid App `client_assertion` to the Org `/oauth/token`
     endpoint, `authenticated_client?` verifies the assertion and consumes its `jti` in
     `SecurityConsumedJti` before `exchange_authorization_code!` / `exchange_refresh_token!`
     rejects the realm mismatch.
   - Fix: Verify `client.resource_type == expected_resource_type` inside `authenticated_client?`
     before calling `OidcClientRegistry.verify_client_assertion`, returning `invalid_client`
     without consuming `jti`.
   - Regression test: Sending a valid App client assertion to the Org token endpoint returns
     `invalid_client` and writes no `SecurityConsumedJti` row.

2. **Authorization code replay fails to revoke grants for clients without a back-channel logout URI**
   - Code: `app/operations/op_authority_stop_committer.rb:335-344`,
     `app/values/oidc_client_stores_static_client_store.rb:88-96`.
   - Risk: On authorization code replay, `OidcAuthorizationCodeRedemptionService#refuse_replay`
     calls `OpAuthorityStopCommitter.stop_grant`. Inside the transaction, `record_participant!`
     calls `OidcClientStoresStaticClientStore.backchannel_logout_uri(live.oidc_client_id)`, which
     raises `KeyError` for any client outside `FIRST_PARTY_RP_SPECS` (such as OIDF conformance
     test clients), rolling back the grant revocation and leaving previously issued access tokens
     active.
   - Fix: Skip back-channel logout participant creation when a client has no registered
     back-channel logout URI, while still committing the authority stop and revoking the grant.
   - Regression test: Replaying an authorization code for a client without a back-channel logout
     URI still revokes the `OpAppGrant`, and a subsequent `/oauth/userinfo` call with the issued
     access token returns HTTP 401.

3. **UserInfo returns HTTP 400 instead of HTTP 401 for `Authorization: Bearer`**
   - Code: `app/controllers/concerns/oidc_op_endpoint.rb:65-75, 82-84`.
   - Risk: Presenting a DPoP-bound access token with `Authorization: Bearer ...` currently returns
     HTTP 400 `invalid_request`, whereas RFC 9449 §7.1/7.2 and `FAPI2SPFinalDpopNegativeTests`
     typically expect HTTP 401 with `WWW-Authenticate: DPoP`.
   - Fix: Confirm the exact status expectation against `FAPI2SPFinalDpopNegativeTests` and return
     HTTP 401 `WWW-Authenticate: DPoP error="invalid_token"` (or `DPoP`) for wrong authorization
     scheme if required.
   - Regression test: Presenting a DPoP-bound token with `Authorization: Bearer` to
     `/oauth/userinfo` returns the expected status and `WWW-Authenticate: DPoP` challenge.

## Confirmed controls (no action required)

- End-to-end bindings across PAR, browser nonce, authorization code, grant, and DPoP key are
  enforced with row locks and DB-backed single-use `jti`/`nonce` stores separated by realm.
- `/oauth/userinfo` verifies `OpAppGrant` active state on the writer DB under lock, preventing
  revoked-grant access token use.
- `config/initializers/filter_parameter_logging.rb` and `JitLogEvent.format`
  (`ObservabilityRedactor`) cover OAuth/OIDC/DPoP tokens, proofs, verifiers, assertions, and PII;
  no raw secret logging was observed in reviewed Visa OIDC paths.

## Done when

- All three items have implementation fixes and passing regression tests, with no weakening of
  App/Org isolation or audit/stop durability.

Related: [Visa App certification plan](2026-11-24-visa-app-certification-plan.md) ·
[FAPI 2.0 Security Profile Final](2026-11-24-visa-app-fapi-2-security-profile-final.md) ·
[Verify Visa App UserInfo with DPoP](2026-11-24-visa-app-userinfo-dpop-verification.md)
