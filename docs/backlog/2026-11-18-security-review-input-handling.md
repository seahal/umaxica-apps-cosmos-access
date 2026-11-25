# Input handling, redirects and outbound destinations

Deferred for owner review at the [18 November audit baseline](2026-11-18-security-review.md).
The open decision concerns which configured external services should use the public-address
check at connection time. The code review found a difference in coverage. It did not establish
a public request that selects an arbitrary URL or reaches an internal or metadata address.

## Outbound requests and redirects

- Back-channel logout key retrieval requires HTTPS and opts into public-address validation. The
  adapter checks the entire DNS answer set, refuses a set
  containing a blocked address, and pins an accepted address to the socket. The reviewed
  client does not follow redirects. This covers loopback, private and link-local destinations
  for this caller. The Governance revocation key-fetch path was removed on 2026-11-23 with its
  push receiver; no pull replacement exists. [Connection adapter](../../app/lib/outbound_http/connection_adapter_port.rb#L31),
  [logout delivery](../../app/adapters/oidc_backchannel_logout_client.rb), and
  [removal order](../../plans/2026-11-14-governance-revocation-push-removal-work-order.md).
- Base RP and Jump key retrieval use fixed or deployment-configured HTTPS destinations.
  They use the HTTP builder's default, which omits the public-address check. The review also
  found this distinction on provider requests such as Apple key retrieval. DNS resolution
  and deployment configuration are consequently part of the trust boundary. Public endpoint
  availability and key-fetch volumes are tracked under [request budgets](2026-11-18-security-review-request-budgets.md).
  [HTTP defaults](../../app/lib/outbound_http/connection.rb), [Base keys](../../app/adapters/base_relying_party_jwks_client.rb),
  [Jump keys](../../app/values/jump_rt_return_verifier.rb) and [Apple keys](../../app/adapters/external_authentication/apple_notification_jwks_cache.rb).
- The local return-path resolver checks both encoding and URL structure. It refuses control
  characters, protocol-relative targets, schemes and hosts. OAuth authorization separately
  checks the redirect URI against the registered values for the client and realm. The Jump
  return handler redirects to the verified local request URI with the return token removed.
  [Path resolver](../../app/resolvers/redirects_path_target_resolver.rb),
  [OIDC redirect policy](../../app/policies/oidc_redirect_uri_policy.rb) and
  [Jump return handler](../../app/controllers/concerns/jump_rt_return_verification.rb).

If selected, inventory the owner and intended address class of each destination, including
local-only integrations, then verify the intended policy with controlled DNS and transport
doubles. A useful acceptance check is refusal before a socket opens when any DNS answer is
disallowed, while a valid configured public service still works. The original review made no
requests to private networks or cloud metadata services. [Outbound network decision](../../adr/cosmos-outbound-network-access-policy.md).

## Other inputs traced

| Boundary | Observation and limits |
| --- | --- |
| SQL and Valkey | The checked SQL advisory locks convert their inputs to integers or derive numeric lock keys. The Valkey authorization-code store passes keys and arguments separately to fixed Lua code. No externally controlled SQL, NoSQL or search expression was identified on the reviewed application paths. The operator SQL dashboard has its own server-side admission. [OP lock](../../app/operations/op_authority_stop_committer.rb#L206), [signup lock](../../app/services/sign_up_email_pending_guard.rb), [Valkey store](../../app/services/valkey/auth_state/authorization_code_store.rb#L233) and [Blazer middleware](../../config/initializers/blazer.rb). |
| Rendering and executable content | The application-source review found no request input reaching shell or process execution, Ruby or JavaScript evaluation, raw HTML insertion, or an unsafe object loader. The search included `exec`, `spawn`, `eval`, `new Function`, `innerHTML`, `dangerouslySetInnerHTML` and `document.write`. Rails configures JSON for application messages. No reachable Markdown, template, CSV, mail-header or response-header injection was identified. Embedded third-party engines and their dependencies also have separate advisory coverage. [Rails configuration](../../config/application.rb), [route inventory](2026-11-18-security-review-authentication-and-authorization.md) and [dependency review](2026-11-18-security-review-dependencies.md). |
| Files and object storage | No public application route accepting an upload or reading a caller-selected filesystem path was identified. Active Storage is absent from the enabled railties. The Terraform module configures S3 public-access blocks. Actual bucket policy, deployed objects and asset-host rules require deployment evidence. [Railties](../../config/application.rb), [bucket configuration](../../terraform/modules/object_storage/main.tf) and [existing storage backlog](2026-11-10-access-no-object-storage.md). |
| Logs and email | CSP intake allowlists fields, limits strings and strips URL queries before emitting events. Accepted array elements can each generate a log entry. Raw ActionMailer logging is disabled. Request and exception redaction, CI retention and stopped credential-delivery routes have their own records. [CSP intake](../../app/services/csp_violation_report_intake.rb), [mailer configuration](../../config/application.rb) and [diagnostics review](2026-11-18-security-review-diagnostics-and-secrets.md). |

Revisit the relevant row when Access gains a new file, content-rendering, search, messaging
or HTTP destination entry point. The negative results above are scoped to the surfaces wired
at the audit baseline.
