# Base App FAPI login implementation record

This file records implementation evidence for the accepted design in [`spec.md`](spec.md). It is not
a conformance claim. Each entry records the source revision, commands, results, and remaining gaps
without recording credentials, tokens, cookies, proofs, or authorization URLs.

## WP1 — current-boundary reproduction

Baseline source: Access `66f2ad052`; Governance `29d72ed24`.

### Public endpoint observations

The existing local Access development process was queried on its configured local HTTPS host names.
Sensitive query values were synthetic and redacted from this record; redirects were not followed.

| Boundary                                                                                                     | Observation                                                                                                                                                                                                 |
| ------------------------------------------------------------------------------------------------------------ | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Auth App `GET /sign/in` and `GET /sign/up`                                                                   | `503`; both use the unavailable-ceremony endpoint.                                                                                                                                                          |
| Visa App `GET /oidc/result`                                                                                  | `503`; result completion is unavailable.                                                                                                                                                                    |
| Visa App `POST /oauth/par` with an empty body                                                                | `404`; no PAR route is registered.                                                                                                                                                                          |
| Visa App `GET /.well-known/openid-configuration`                                                             | `200`; `response_types_supported` is `code`, but token endpoint authentication also advertises `client_secret_post` and `none`; no PAR endpoint, PAR requirement, or DPoP algorithm metadata is advertised. |
| Visa App authorization GET with `response_type=id_token`, registered callback, `openid`, and synthetic state | `302` to that registered callback with `unsupported_response_type`, `iss`, and the same synthetic state. No ID token is issued.                                                                             |
| Governance Base App start and callback                                                                       | Existing routes run the legacy `response_type=id_token` plus Jump flow. Callback tests use a fake JWKS and do not traverse Access.                                                                          |

The inspected routing maps Base App sign-in, sign-up and passkey endpoints to
`Auth::App::UnavailableCeremoniesController`; the Visa result route is also unavailable. The token
exchange coordinator refuses the authorization-code grant. The public endpoints therefore cannot
complete an RP → Visa → Auth → Visa → RP login at baseline.

### Baseline test results

Commands were run with the repository's approved `direnv` environment and isolated test databases.

| Repository | Command scope                                                                                                                                                                                                                                                                   | Result                                                    |
| ---------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------- |
| Access     | `test/integration/visa_authorization_start_boundary_test.rb`, `test/controllers/auth/ceremony_unavailable_test.rb`, `test/controllers/visa/ceremony_unavailable_test.rb`, `test/services/oidc_token_exchange_boundary_test.rb`, `test/services/oidc/discovery_document_test.rb` | 37 runs, 1,066 assertions, 0 failures, 0 errors, 0 skips. |
| Governance | `test/integration/base_rp_entrypoints_test.rb`, `test/controllers/base/app/oidc/callbacks_controller_test.rb`, `test/integration/oidc_rp_default_landing_test.rb`                                                                                                               | 13 runs, 190 assertions, 0 failures, 0 errors, 0 skips.   |

The Governance tests verify only its legacy RP behavior. They do not establish an Access/Governance
end-to-end login.

### Readiness findings

- A local user-verified passkey is still needed for the full browser ceremony; no real credential
  was used or copied into this record.
- The FAPI PS256 policy is not implemented consistently at baseline. The Access DPoP verifier
  currently accepts ES256/ES384 and does not accept PS256.
- The accepted Base login profile excludes Jump from the browser journey, while existing Access and
  Governance decisions require Jump-carried signed handoffs for credential/account lookup and
  registration acknowledgement between those services. This is an implementation dependency for the
  Auth ceremony and must be resolved without weakening the accepted no-Jump login path.
- CloudFront TLS 1.3, external log-sink leakage checks, real-browser navigation behavior, key
  provisioning/rotation, and mandatory FAPI conformance remain deployment or release gates.
- The Base App step-up flow is intentionally disabled at cutover; its FAPI migration and
  reactivation remain mandatory under AC-9 and its backlog item.

No full login, browser credential ceremony, or FAPI conformance result was established in WP1.

## WP2 — authorization-code-only profile and Access persistence

Source: Access `66f2ad052` plus the WP1 record commit. Governance remains at `29d72ed24`; no
Governance implementation files were changed in this package.

### Changes

- Base App and Base Org now use `response_type=code`; the Access resolver, transaction model, static
  client registry and token coordinator no longer retain the front-channel `id_token` exception.
  Unsupported implicit and hybrid response types are rejected.
- Authorization requests in this profile require PKCE `S256` and persist only code transactions.
- Added realm-local PostgreSQL tables and constraints for pushed requests, PAR context, retry
  receipts, authorization-code digests and Visa/Auth bootstrap tickets for both App and Org.
- Changed `chk_client_oidc_txns_response_type` and `chk_operator_oidc_txns_response_type` to permit
  `code` only. The migration checks for existing non-code rows and aborts rather than silently
  rewriting them.
- Existing local App and Org databases contained zero non-code authorization transactions before
  applying the cutover. The migrations were applied in development and test databases. The tracked
  App and Org structure dumps were generated from the migrated development databases.

### Verification

Command:

```text
direnv exec . env RAILS_ENV=test bin/rails test \
  test/resolvers/oidc_authorize_request_resolver_test.rb \
  test/services/oidc/client_registry_test.rb \
  test/models/concerns/oidc_authorization_transactionable_test.rb
```

Result: 70 runs, 495 assertions, 0 failures, 0 errors, 0 skips. The six new migration files also
pass the repository RuboCop checks; `git diff --check` is clean.

`db:verify_no_schema_drift` does not pass in this local environment. The local PostgreSQL server is
18.7 and its `pg_dump` emits `pg_attver` metadata and constraint formatting changes across existing
structure snapshots, including databases outside this task. Only the two Base Access structure files
are included in this package; unrelated snapshots are not regenerated. This environment-wide
schema-dump discrepancy remains to be checked in the repository's pinned CI database environment.

WP2 establishes the profile and durable Access schema only. PAR endpoint behavior, PS256 client
assertion enforcement for PAR, DPoP binding, Auth ceremony and the browser journey are not yet
implemented or verified.

## WP6 — authorization code redemption and client assertion alignment

Access `860a49856` implements Base App code redemption using the PostgreSQL authorization
transaction. The exchange checks PKCE, the registered redirect URI and the PAR sender key. A DPoP
nonce challenge precedes consumption. Successful redemption issues a DPoP access token and an ID
token without a refresh token. The old Valkey code store was removed.

Governance `8220b30bf` uses the Visa issuer as the client assertion audience. A subsequent signed
assertion regression showed that Governance still emitted a 300-second lifetime while Access
enforced a 60-second maximum. Governance `bfa40b6f8` aligns the issuer with that maximum.

Local verification with `direnv exec . env RAILS_ENV=test bin/rails test` and isolated test
databases:

| Repository | Scope                                                                                    | Result                                                   |
| ---------- | ---------------------------------------------------------------------------------------- | -------------------------------------------------------- |
| Access     | Token exchange, Visa PAR and revocation, token claims, DPoP and related regression tests | 284 runs, 2,511 assertions, no failures, errors or skips |
| Access     | Lifecycle, CSRF, cross-service authentication, identity and WebAuthn guards              | 39 runs, 443 assertions, no failures, errors or skips    |
| Governance | First-party assertions, Visa revocation client and Org identity endpoints                | 8 runs, 111 assertions, no failures, errors or skips     |

## WP7 — cross-repository decision mismatch

The accepted Access amendment and this spec require Governance to call Visa over the back channel
for authenticated PAR and code redemption. The accepted Governance copy of
`adr/oidc-authorization-code-only-implicit-and-hybrid-non-adoption.md` still requires the Base
front-channel flow and permits only JWKS reads as server-side calls during sign-up and sign-in.
Reconcile the Governance decision before wiring those calls. The existing Auth work covers enrolled
passkeys. The separate Auth App registration entry still points to the unavailable ceremony. The
Base browser journey, registration, and FAPI conformance remain unverified.
