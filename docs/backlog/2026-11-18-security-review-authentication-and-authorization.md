# Access authentication, public routes and object authorization

Deferred for owner review. This inventory records which operations could reach account or session
state at the [audit baseline](2026-11-18-security-review.md). The development router had 268
entries, including 253 directed to Auth or Visa controllers. Reachability from the internet depends
on the host, environment and edge policy. The full route declarations retain the HTTP methods, realm
differences and individual ceremony names. [Access routes](../../config/routes.rb),
[Auth routes](../../config/routes/auth.rb), [Visa routes](../../config/routes/visa.rb).

## Entry points and effects

| Surface or caller                   | Operations and server-side outcome                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  |
| ----------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Auth and Visa, both realms          | JWKS and robots serve public information. Revision, health, liveness, readiness, startup and the machine-readable health and revision routes serve operational information. CSP intake accepts bounded anonymous telemetry. The health policy assigns external blocking to Cloudflare. [Health policy](../../adr/internal-health-endpoint-edge-isolation.md), [CSP intake](../../app/controllers/concerns/csp_violation_report.rb).                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| Auth                                | Sitemap is public. Registration, sign-in, contact confirmation, OTP delivery and resend, social sign-in and callback, step-up and handoff routes go to unavailable controllers. Calling these actions directly reaches a 503 at the action and cannot issue an account, session or delivery. Earlier request filters can refuse sooner. Apple notifications on App have their own size and signature checks and still return 503 after successful verification. [App refusal](../../app/controllers/auth/app/unavailable_ceremonies_controller.rb), [Org refusal](../../app/controllers/auth/org/unavailable_ceremonies_controller.rb), [Apple notification](../../app/controllers/auth/app/apple/notifications_controller.rb).                                                                                                                                                                                                                                     |
| Visa protocol                       | Discovery and JWKS publish OP metadata. An anonymous authorization start can persist a pending handoff after validating the registered client and realm-specific redirect URI by exact match. It does not sign a user in. Code exchange is unavailable. Refresh exchange and revocation authenticate the client and check the applicable credential. UserInfo validates the bearer token and currently returns 503 even after successful authentication. [Start](../../app/controllers/concerns/oidc_authorization_start.rb), [URI policy](../../app/policies/oidc_redirect_uri_policy.rb), [token exchange](../../app/services/oidc_token_exchange_coordinator.rb), [UserInfo](../../app/controllers/concerns/oidc_op_endpoint.rb).                                                                                                                                                                                                                                |
| Visa browser and service operations | Logout display, confirmation and completion have separate request and session checks. Visa resolves browser sessions server-side and can rotate a refresh cookie when the access credential is absent. Device Bound Session Credentials (DBSC) registration and renewal operate on existing session state. Sensitive admission, its session update and confirmation authenticate the RP and bearer before refusing unavailable operations. The Governance push revocation receiver was removed on 2026-11-23; no pull replacement exists, and retained APP receipts are still read during result finalization. [Logout](../../app/controllers/concerns/sign_oidc_logout.rb), [browser session resolution](../../app/controllers/concerns/op_browser_session_request.rb), [sensitive admission](../../app/controllers/visa/app/api/v0/sensitive_admissions_controller.rb), [removal order](../../plans/2026-11-14-governance-revocation-push-removal-work-order.md). |
| Operator tools                      | Mission Control Jobs, Flipper, Blazer, PgHero, Swagger and Coverband apply server-side Basic authentication on dedicated hosts. The development inspection confirmed that Basic authentication precedes both Swagger middleware stacks, including the document-serving API. Revoking an individual staff role does not rotate a shared tool password. Whether the outer Cloudflare Access policy denies that person requires the deployed policy. [Tool routes](../../config/routes.rb), [Mission](../../config/initializers/mission_control_jobs.rb), [Flipper](../../config/routes/flipper.rb), [Swagger API](../../config/initializers/rswag_api.rb), [Swagger UI](../../config/initializers/rswag_ui.rb).                                                                                                                                                                                                                                                       |

The review found no routed user, tenant, project or file CRUD, general-purpose user API key, GraphQL
operation, RPC surface, Server Action, application Action Cable subscription, public upload or
Active Storage download. Development diagnostics add framework routes outside the business
controllers. Development live reload is conditional. No live-reload mount appeared in the inspected
table. [Framework selection](../../config/application.rb),
[development diagnostics](../../config/environments/development.rb),
[live reload](../../config/initializers/rails_live_reload.rb).

## Ownership and authorization checks

- The access-token authenticator checks the signed token, loads the active root from the writer,
  finds the device using both its ID and the root owner's public ID, and compares the expected
  subject with `sub`. Sensitive admission also requires the fixed RP, an active grant, and matching
  root and device IDs. Logout checks the grant's client, device and subject. At the audit baseline,
  the Governance command validated its signature before it locked the target and checked ownership;
  that push writer was removed on 2026-11-23. These traces did not establish an IDOR/BOLA by
  substituting a URL, query or body identifier.
  [Token and device lookup](../../app/services/oidc_access_token_authenticator.rb#L117),
  [admission](../../app/controllers/visa/app/api/v0/sensitive_admissions_controller.rb),
  [logout](../../app/controllers/concerns/sign_oidc_logout.rb),
  [removal order](../../plans/2026-11-14-governance-revocation-push-removal-work-order.md).
- The base policy denies CRUD and starts collection scope empty. Its role helpers obtain the
  organization from the target record and consult the actor's role there. No inspected active
  permission decision derived an administrative role from an editable profile, email address,
  request body, local storage or unverified JWT claim. Canonical accounts, memberships and roles
  belong to Governance. [Policy](../../app/policies/application_policy.rb),
  [ownership decision](../../adr/access-is-a-pure-openid-provider.md).

## Reopening and smaller disclosures

The disabled ceremonies provided no path around UI CAPTCHA or input validation to create an account,
send a code or use an unverified identity. Their refusal does not test how admission will work after
integration. No public password-reset flow was found. Organization invitation creation, validation
and consumption all refuse. Randomness, expiry, replay under concurrency and account existence
disclosure for a future reset or invitation flow remain open for its implementation.
[Invitation service](../../app/services/org_invitation_service.rb),
[reset backlog](2026-10-22-password-reset-abuse-policy.md),
[invitation backlog](2026-10-22-invitation-email-abuse-policy.md).

A narrower response difference exists today. After client authentication, refresh exchange resolves
a grant by public ID and emits different error descriptions for an unknown reference, a client
mismatch and an inactive session before the final verifier check. This can reveal grant state to a
caller with a registered client credential and a candidate grant reference. The review found no
anonymous bulk account, invitation, API-key or payment enumeration and did not measure timing or
response-size distributions. A future decision could expose one protocol error for these cases while
retaining the internal reason.
[Lookup and rotation](../../app/operations/oidc_refresh_token_issuer.rb),
[coordinator](../../app/services/oidc_token_exchange_coordinator.rb),
[error rendering](../../app/controllers/concerns/base_oauth_token_endpoint.rb#L17).

The token action reads the refresh token, client assertion and other credential fields from merged
Rails parameters. A POST therefore allows URL query values into argument construction. Client
authentication still applies. URLs can be recorded upstream of Rails filters, including when
authentication fails. No actual proxy-log disclosure was observed. If selected for change, decide
which inputs must come from the request body and cover query-only and conflicting values.
[Token input](../../app/controllers/concerns/base_oauth_token_endpoint.rb#L27),
[parameter filtering](../../config/initializers/filter_parameter_logging.rb).
