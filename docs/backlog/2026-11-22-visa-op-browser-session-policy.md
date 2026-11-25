# Should Visa Retain an OP Browser Session?

Status: pending independent analysis. Owner: Access. Scope: Visa App and Org.

When a relying party (RP) redirects a browser to Visa, should Visa, as the OpenID
Provider (OP), retain its own authenticated browser session for single sign-on
(SSO)? If so, should Visa retain the current session model, keep a fixed-lived
session that requires reauthentication at expiry, or use another mechanism?
Compare these options with requiring authentication for each authorization request.

## Current behavior to verify

- Visa resolves its access cookie to a Visa root and checks the associated Device
  Session. Each RP owns its own browser session.
  [Session resolver](../../app/resolvers/op_browser_session_resolver.rb)
- For `prompt=none`, Visa can issue an authorization code from an eligible
  existing root. It checks the session and authentication age and returns
  `login_required` when reuse is unavailable. This path does not rotate the
  root or verify the DBSC cookie.
  [Silent authorization](../../app/services/base_fapi_silent_authorization.rb)
- Visa App and Org expose `POST /edge/v0/token/refresh` for their own browser
  credentials. For bound roots, the handler checks the current DBSC cookie before
  rotation. `POST /dbsc/session` handles device-key registration and bound-cookie
  renewal. A prior source search found no product caller for the browser refresh
  route in Access, Governance, Press, or Sphere. Deployed and external callers
  remain unverified.
  [Routes](../../config/routes/visa.rb) ·
  [Browser refresh](../../app/controllers/concerns/op_browser_session_request.rb) ·
  [Open question U-2](../../specs/visa-dbsc-completion/spec.md#implementation-decisions-and-remaining-questions)
- An RP uses the OAuth token endpoint to exchange its own refresh grant.
  Analyze that operation independently of Visa browser session renewal.
  [Token endpoint](../../app/controllers/concerns/base_oauth_token_endpoint.rb)

## Questions for an independent reviewer

1. For OIDC, OAuth 2.0, and the applicable FAPI profile, identify which aspects
   of authentication reuse are required, permitted, or left to Visa policy.
   Check `prompt=none`, `prompt=login`, `max_age`, and `auth_time` against the
   App and Org implementations.
2. For each option, trace first sign-in, a return from a second RP, session
   expiry, logout and revocation, and any upstream social sign-in. Identify
   which flows depend on the Visa root or Device Session and where an expired
   session would require user interaction.
3. Assess the effect of a copied Visa cookie within its validity window and
   after expiry. Explain what the current DBSC check protects, and what
   protection each option would provide for silent authorization.
4. Report a recommendation with code locations, specification sections, and
   any evidence still needed before changing the browser refresh route or
   Visa DBSC. Include a verification plan for App and Org.

Use [OIDC Core §3.1.2](https://openid.net/specs/openid-connect-core-1_0.html#AuthorizationEndpoint),
[OAuth 2.0 §3.1](https://www.rfc-editor.org/rfc/rfc6749.html#section-3.1), and the
[FAPI 2.0 Security Profile](https://openid.net/specs/fapi-security-profile-2_0-final.html)
as starting points.

This item is for analysis only. RP-local DBSC adoption and Chromium request-header
compatibility remain pending separately. Keep verification off shared databases.
