# Restore Base App and Org step-up over FAPI

Open. Mandatory follow-up to the [Base login migration](../../specs/base-app-fapi-login/spec.md).
The owner accepted temporary unavailability on 2026-11-18. Closing overall migration requires AC-9
evidence from both hosts after reactivation.

## Operation inventory before suspension (WP1)

Trace the relevant routes, controller filters, policies, shared concerns and upstream API guards in
Governance and Access. Record each affected operation, HTTP method/path, host, required scope and
user-visible outcome during suspension. The following entries seed the inventory from Governance.
WP1 must confirm coverage, including conditional and bootstrap paths, before cutover.

| Host        | Operation that needs fresh evidence                                    | Starting point                                                                       |
| ----------- | ---------------------------------------------------------------------- | ------------------------------------------------------------------------------------ |
| App and Org | Open protected passkey details                                         | Base identity PasskeysController#show, settings_passkey                              |
| App         | Present an issued secret credential                                    | SecretPresentationsController#create, settings_secret_credential or settings_passkey |
| Org         | Apply, approve, release or review appeals on support enforcement cases | Base Org API support enforcement case controllers                                    |
| Org         | Issue an IAM grant requiring owner verification                        | Base Org API IAM GrantsController and its evidence guard                             |

During suspension, block every protected operation for which fresh step-up is required, including
direct HTTP requests. Record that no protected mutation or new freshness evidence is produced.
Ordinary login, including a recent login as the same user, cannot grant this evidence.

## Work and acceptance

1. Migrate the Base App and Org verifications controllers, verification_base, verification
   completion routes, rp_step_up_cell_registry and the RP registration map. Restore the separate
   HTTPS /verification/oidc/callback on each registered host. In Access migrate the issuer's step-up
   registration, PAR admission, ceremony, code issuance and exchange together. Fence legacy
   in-flight requests and admit no legacy flow during cutover or rollback.
2. Use authenticated PAR, authorization code with PKCE S256, PS256 private_key_jwt client
   authentication and DPoP sender binding under the login profile. Require the expected iss on both
   success and error. Bind state, nonce, client, callback, realm, existing RP session, subject and
   requested operation/scope to this step-up. Verify actual ceremony freshness and required
   assurance before recording evidence.
3. On each host, exercise an inventoried operation end to end through Visa and Auth and back to the
   step-up callback. Verify the matching action succeeds with fresh evidence under its own
   authorization policy. Check all inventory entries after reactivation. Show that ordinary login
   and mismatched subject, session, scope, issuer or callback cannot satisfy the guard. Exercise
   expired/replayed state or code, missing DPoP, cancelled verification and intervening logout.
   Failures leave the operation blocked and write no freshness evidence.
4. Reopen both hosts on the verified FAPI path and record deployed configuration, sanitized browser
   evidence, profile checks and results per realm. Leave AC-9 open while either host remains
   suspended or any required protected-operation check is outstanding.
