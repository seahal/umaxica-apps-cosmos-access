# Enterprise IAM Capabilities Beyond the FAPI Minimum (2026-11-20)

Owner: Access with Governance. Status: open; inventory only, nothing decided. Scope excludes rate
limiting and machine learning. Findings come from keyword searches of both repositories on
2026-11-20 and code read during the day; "not found" means not found by search.

## Federation with customer organisations

- SAML 2.0 (SP and IdP roles): not found.
- Per-customer inbound federation (a customer's Entra ID, Okta, Google Workspace): Org uses Entra
  for Umaxica's own operators only; no per-tenant IdP registration.
- SCIM 2.0 provisioning and deprovisioning: not found.
- Domain verification and home-realm discovery (route `@example.com` to that company's IdP): not
  found.

## Machine-to-machine and API authorization

- `client_credentials` grant: not found (`grant_types_supported` is `authorization_code` and
  `refresh_token`).
- Token Exchange (RFC 8693): not found (search hits are the unrelated code-exchange coordinator).
- Resource Indicators (RFC 8707) and per-API audiences: not found.
- Fine-grained authorization (RFC 9396 `authorization_details`, or relationship-based
  authorization): not found; today scopes plus Governance permissions.

## MCP (the owner reserved one session slot for an MCP client)

The MCP authorization profile (OAuth 2.1 based) expects Dynamic Client Registration (RFC 7591) and
Protected Resource Metadata (RFC 9728): neither found. MCP clients usually run on the user's machine
as public clients with PKCE, which conflicts with decision A7 ("no public clients",
`plans/2026-11-20-fapi-oidc-conformance-gap-review.md`). Decide whether MCP is a separate OAuth 2.1
profile outside FAPI (public clients, PKCE, DPoP), and how it relates to the FAPI-only contract in
`adr/standards-only-op-and-library-based-rps.md`.

## Administration and operations

- Per-customer admin console (users, sessions, methods, policy): not found; the Workspace/Avatar ADR
  exists without admin features.
- Per-customer policy (passkey required, session length, network restrictions): only the global
  `ADVANCED` / `NORMAL` security mode exists.
- Audit export to customer SIEMs (webhook or streaming): Chronicle exists; no export path found.
- Session listing and revocation by users and admins: the session-limit resolution screen (App gap
  work order item 1) is a partial base; admin revocation not found.
- Support impersonation with audit: Governance mentions it; whether as a rule or a feature is
  unverified.
- API keys / personal access tokens for developers: not found.

## Assurance

- FAPI 2.0 Message Signing (JARM, signed requests): not found.
- CIBA (decoupled approval): not found.
- Signing keys in HSM/KMS: the runbook says "secret backend"; HSM/KMS unverified.
- Passkey authenticator allow-list (AAGUID policy): AAGUID handling is display-only.
- Data residency per customer: unverified.

## Suggested order (depends on customer demand)

1. Per-customer IdP federation (OIDC and SAML) and SCIM.
2. `client_credentials` and per-API audiences (RFC 8707): base for M2M and MCP.
3. MCP profile (RFC 7591, RFC 9728, public-client handling) together with the A7 question.
4. Per-customer policy and admin console; audit export.
