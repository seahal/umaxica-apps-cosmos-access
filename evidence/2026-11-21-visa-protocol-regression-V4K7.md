# Visa App and Org protocol regression

Tested Access revision `a5733af3ea98724567ace346662fd250acaca2c0` using
the existing worktree, which contained unrelated edits, and the local
Access test databases.

```sh
direnv exec . env RAILS_ENV=test bin/rails test \
  test/controllers/visa/oauth_{pushed_authorization_requests_controller,refresh_after_stop,token_rate_limit,revocations_controller}_test.rb \
  test/integration/{oauth_authorization_server_metadata,oidc_logout_realm_acceptance,oidc_current_device_logout,oidc_logout_enqueue_failure}_test.rb \
  test/services/oidc/{discovery_document,token_exchange_service,logout_request}_test.rb \
  test/services/dpop/{nonce_service,request_verifier,jti_replay_guard}_test.rb \
  test/lib/dpop_proof_verifier_test.rb
```

Result: 217 tests and 2,459 assertions passed, with zero failures, errors,
or skips. The selected tests cover metadata, PAR, refresh after root stop,
token endpoint rate limiting, revocation, DPoP verification and replay checks,
and logout handling. This was a Rails regression run. The full CI gate,
browser acceptance, reference RP interoperability and staging conformance
remain separate verification items.

## Registered client coverage

At `f50c760795263b7a4cb246abe1b58f36f5c8e191`, the following run passed
89 tests and 983 assertions with zero failures, errors or skips. It used
the existing Access test databases and unrelated worktree edits.

```sh
direnv exec . env RAILS_ENV=test bin/rails test \
  test/controllers/visa/oauth_pushed_authorization_requests_controller_test.rb \
  test/values/oidc_client_registry_test.rb \
  test/services/oidc/client_registry_test.rb \
  test/services/base_auth_admission_public_contract_test.rb
```

The Core App and Core Org case exercises both interactive and silent
PAR authorization. The admission code checks a registered realm client
and its allowed redirect against the persisted PAR context. Registry checks
cover the configured confidential clients and required signing keys. These
tests establish local behavior for those cases. External RP interoperability
and staging conformance remain open.

## Cross-repository PAR smoke test

Governance `42c94f325c5187ee5a94dcd617b883ba8d249693` generated the
client assertions and DPoP key thumbprints under its test configuration.
Access `a5390dd6c` ran its actual PAR controller in separate Rails
runner processes with App and Org OP roles. The probe used synthetic
state, nonce and PKCE challenge values and the registered redirect URI
from Access. With the same temporary App public-key override used in the
logout check, both OPs returned 201, a request URI and an expiry in 1–60
seconds. Org used its existing test key registration. No credentials files
were changed. No browser authorization, code exchange or Governance
session creation was exercised by this probe.

The callback registration was checked separately at Governance
`42c94f325` and Access `71c025577`. A real Governance `POST /sign?ri=jp`
returned 303 for each realm with a substituted PAR transport. The exact
`redirect_uri` passed to the transport was accepted by Access's registered
client lookup in both cases. Both paths were `/oidc/callback`. The runner
enabled the test-only in-memory FQDN flags. The check did not follow the
redirect or exchange an authorization code.
