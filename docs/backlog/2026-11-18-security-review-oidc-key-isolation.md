# OIDC key isolation across local environments and relying parties

Deferred for owner review. The [audit baseline](2026-11-18-security-review.md) records the
revision and scope. Environment separation and custody of relying-party (RP) signing keys are
independent decisions.

## Development and test share local OIDC trust settings

Separate development and test boots in the same worktree yielded matching Visa App public key
sets, a matching representative RP public key set, the same Visa App issuer and the same token
endpoint. The generic Auth JWT issuer differed. These were equality checks on public configuration.
The review did not submit a token issued in one environment to the other or inspect deployed keys.
[Local boot configuration](../../config/initializers/jwt.rb),
[Visa issuer and endpoint selection](../../app/values/oidc_issuer.rb).

The installer gives newly generated keys environment-specific IDs, then stores them in one file
under namespace keys shared by both environments. Reuse checks the key pair against its stored
ID without checking the current environment's expected ID. Normal access-token and ID-token
verification checks signatures, issuer, audience and time claims. Matching trust settings can
satisfy these checks in either environment when the expected audience also matches. Live root,
device, client and scope checks can still reject individual requests. This was a high-priority
local isolation finding. Production acceptance and end-to-end cross-environment authentication
remain unverified. [Local key reuse](../../lib/jit_security_jwt_local_keyset_installer.rb#L103),
[access-token verification](../../app/values/security_jwt_auth_access_token_codec.rb),
[ID-token verification](../../app/values/security_jwt_oidc_id_token_codec.rb),
[live resource checks](../../app/services/oidc_access_token_authenticator.rb).

If selected, define which trust material belongs to development and which belongs to test.
Acceptance should cover independent boot in either order, restart within the same environment
and refusal of a peer-environment signature even when both environments use the same client ID
and hosts. Existing local sessions and saved key material need an explicit transition decision.

## Access requires private keys owned by RPs

At startup the registry requires private signing keys for multiple client namespaces in non-RP
processes, including Visa. The incoming client assertion verifier uses the registered public key
and checks algorithm, issuer, subject, audience and expiration. Compromise of a process holding
RP private keys can therefore affect those RPs' identities. The high impact depends on access to
the process or its key material. The audit found a custody requirement and no evidence of a leak.
[Registry role selection](../../lib/jit_security_jwt_registry.rb#L219),
[boot checks](../../config/initializers/jwt.rb),
[assertion verification](../../app/values/oidc_client_assertion_jwt.rb#L76).

The [signing ADR](../../adr/cosmos-jwt-ps256-and-op-signing-in-aws-kms.md) assigns signing key
ownership by repository. For a future change, identify which process signs for each client,
then verify that the OpenID Provider boots and validates incoming assertions with public
verification material alone for clients owned elsewhere. The earlier
[split-key backlog](../../plans/archive/0004-closed-backlog-2026-11/2026-11-08-jwt-key-handling-after-cosmos-split.md) records the design history.
The audit did not change the algorithm, rotate keys or revisit the deferred KMS decision.

## 2026-11-20 review follow-up

Static review of `79d4cc443aa8e1c771372bacd4fa5cc2ee91be9c` with local changes. Deployment reachability, runtime exploitation and remediation were unverified.

### OIDC signing key isolation

High priority, high difficulty. Non-RP roles require several RP signing keys at boot, increasing the impact of a process compromise. Restrict private keys to their signing roles and provide public keys to verifiers. [jit_security_jwt_registry.rb](../../lib/jit_security_jwt_registry.rb).
