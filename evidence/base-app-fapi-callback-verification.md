# Base App FAPI callback verification

Access HEAD: `86e3efc0c`. Governance HEAD: `ff498a477`. These runs used the local working trees,
which also contained uncommitted changes.

| Repository | Command                                                                                                                                                                                      | Result                  |
| ---------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------- |
| Access     | `direnv exec . bin/rails test test/services/visa/app/oidc_authorization_result_finalizer_test.rb`                                                                                            | 11 runs, 107 assertions |
| Access     | `direnv exec . bin/rails test test/services/oidc_token_exchange_boundary_test.rb test/controllers/visa/app/oidc/results_controller_test.rb`                                                  | 11 runs, 57 assertions  |
| Governance | `direnv exec . bin/rails test test/operations/base_fapi_login_finalizer_test.rb test/operations/base_fapi_login_exchange_operation_test.rb test/integration/base_fapi_browser_entry_test.rb` | 8 runs, 62 assertions   |

All runs reported zero failures, errors and skips. The Visa finalizer suite covers atomic code
issuance, DPoP nonce challenge and retry, sender-bound issuance, rejection of an incorrect verifier
or redirect URI, and rollback on signing failure. The Governance exchange suite substitutes the HTTP
client and JWKS lookup. These tests do not establish interoperability between running services.

The local navigation trace in [Auth navigation](base-app-fapi-auth-navigation.md) ends with HTTP 200
at the passkey page. A browser passkey submission, the cross-service token exchange and Base session
establishment remain unverified. The App registration ceremony remains unavailable.
