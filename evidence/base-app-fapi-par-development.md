# Base App FAPI development PAR verification

Access baseline `e5bef3188` plus the credential and registry edits in this change. Governance
`ff498a477`. No deployment credentials were changed.

| Check                 | Command or route                                                                                                                                                                         | Observation                                                                                                                                                                                                                                                                           |
| --------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Governance public key | `curl` to the local port 3020 with the configured Base host and `/.well-known/jwks.json`                                                                                                 | HTTP 200, PS256 signing key `development-governance-ps256-a`                                                                                                                                                                                                                          |
| Access key registry   | `direnv exec . env -u OIDC_CLIENT_BASE_RP_APP_WW_PUBLIC_KEYSET bin/rails runner`, followed by registry reload and public key lookup for the Base App client                              | Encrypted registration loaded. Global kid uniqueness validation passed.                                                                                                                                                                                                               |
| Browser start         | `curl` to local port 3020 with the configured Base host, GET and POST `/sign?ri=jp`, using a temporary cookie jar and the issued CSRF field                                              | Before the change, PAR returned 401 and Base redirected to interruption. After the Access development reload, Visa returned 201 and Base returned 303 to Visa authorization with a request reference. Governance issues this redirect only for a PAR expiry between 1 and 60 seconds. |
| Regression tests      | `direnv exec . env RAILS_ENV=test bin/rails test test/controllers/visa/oauth_pushed_authorization_requests_controller_test.rb test/unit/jit/security/jwt/local_keyset_installer_test.rb` | 21 runs, 185 assertions, no failures or errors.                                                                                                                                                                                                                                       |
| Queue database        | `pg_isready -h 127.0.0.1 -p 5432 -d development_queue_db` and a read-only `SELECT 1` using the Rails `queue` configuration                                                               | Both succeeded during verification. The earlier worker registration failure was not reproduced and its timing is unconfirmed. Queue settings point at host PostgreSQL port 5432.                                                                                                      |

The live check ends at Visa authorization. Access did not receive a live token exchange during this
check, so cross-service DPoP thumbprint continuity and browser session completion remain unverified.
Auth App registration entry and submission still point to the unavailable ceremony. Org still uses
the previous Jump and front-channel flow and needs its own rollout and verification.

Tests use isolated fixture keys. Real cross-process test runs need to pin the participating
Governance test public key in Access. Production needs the Governance KMS public key registered out
of band and the corresponding KMS signing and rotation workflow. Removing the legacy Access client
private key and active kid needs a separate change to signer ownership and the required namespace
boot checks.
