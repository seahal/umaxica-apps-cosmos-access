# Request limits and the shared resources they protect

Deferred for owner review. At the [audit baseline](2026-11-18-security-review.md), some
unauthenticated requests could consume network, cryptographic, database or logging work before
reaching a limit on that work. The review traced the application code. It did not load-test the
service, observe a denial of service, contact an identity provider, or inspect live CDN, WAF,
email or SMS provider quotas.

## Signing-key retrieval and signature verification

| Entry point | Observed cost and enforcement | Decision to revisit |
| --- | --- | --- |
| Visa browser authority, App and Org | Jump return verification runs before the ordinary 300-per-minute IP callback. The verifier can complete the response there. An unknown signing-key ID can refresh the configured Jump key set, with negative caching per key ID. Request threads and the remote service can incur work before the ordinary IP counter. [Authority callbacks](../../app/controllers/visa/app/authority_controller.rb#L33), [return handling](../../app/controllers/concerns/jump_rt_return_verification.rb), [key cache](../../app/values/jump_rt_return_verifier.rb). | Consider a budget before verification and a refresh interval shared by each issuer, with concurrent fetches combined. Preserve normal rotation and bounded refusal when the key source is unavailable. |
| Governance push command (removed 2026-11-23) | At the audit baseline, a 20-per-minute IP limit and bounded body preceded signature verification, which fetched the configured HTTPS JWKS. The push receiver and verifier were removed under the accepted owner decision; no pull replacement exists. | Closed for the retired push path. Future pull verification needs its own budget review. [Removal order](../../plans/2026-11-14-governance-revocation-push-removal-work-order.md), [architecture](../../adr/access-is-a-pure-openid-provider.md). |
| Apple notification | The App controller limits requests to 60 per minute per IP and caps the body at 32 KiB. An unknown key ID can invalidate a shared one-hour cache and trigger a fresh Apple JWKS fetch. This happens before a verified event is available, even while notification processing ultimately returns 503. [Controller](../../app/controllers/auth/app/apple/notifications_controller.rb), [cache loader](../../app/adapters/external_authentication/apple_notification_jwks_cache.rb). | Consider a minimum refresh interval and coalescing concurrent refreshes while accepting legitimate upstream key rotation. |
| Sensitive admissions | Both realms authenticate the fixed RP assertion on the create, session update and confirmation endpoints. These controllers inherit directly from `ActionController::API`. No application limit before public-key verification was found there. An invalid request can incur verification cost without obtaining authority. [Admission](../../app/controllers/visa/app/api/v0/sensitive_admissions_controller.rb), [session and confirmation](../../app/controllers/visa/org/api/v0/sensitive_admission_sessions_controller.rb), [assertion verification](../../app/values/oidc_client_assertion_jwt.rb). | Decide whether to add an application budget before signature verification and establish what the edge protects. |

## Counter failures and successful authorization starts

The token, UserInfo and OAuth revocation endpoints declare IP limits of 10, 60 and 20 per minute
respectively. OAuth revocation also declares 600 per minute per authenticated client. The native
Rails limiter in the pinned Action Pack increments its store and rejects only if a count exists
and exceeds the limit. RedisCacheStore can return nil after a connection failure. The configured
handler logs the error, so this counting layer can admit a request during a Valkey outage. The
remaining authentication and object checks still run. [Token](../../app/controllers/visa/app/oauth/tokens_controller.rb),
[UserInfo](../../app/controllers/visa/app/oauth/userinfos_controller.rb),
[revocation](../../app/controllers/visa/app/oauth/revocations_controller.rb),
[development store](../../config/environments/development.rb),
[error handler](../../lib/umaxica/valkey/store_error_handler.rb),
[pinned Rails limiter](https://github.com/rails/rails/blob/9ba8b1edeeacccb1ff5d2497432242eeddf48aed/actionpack/lib/action_controller/metal/rate_limiting.rb#L97-L99).

The Visa OAuth authorization start has a separate limiter. Its IP/surface, browser/client and
client/redirect-host counters are checked in order. Over-limit requests return 429. Missing or
invalid counts and recognized backend errors stop the request with 503. A validated start can
persist a pending authorization and admission handoff even while sign-in is unavailable. The 429
response identifies the matched rule, a low-impact disclosure of rate-limit policy. A later
decision can distinguish the counter behavior required for each operation and the diagnostic
information needed in public responses. [Limits](../../app/values/rate_limit_profiles.rb),
[counter checks and response](../../app/controllers/concerns/oauth_authorize_rate_limit.rb#L26),
[authorization start](../../app/controllers/concerns/oidc_authorization_start.rb).

## Logs, databases and delivery quotas

- Anonymous CSP intake limits each IP to 120 requests per minute and each body to 64 KiB.
  Each accepted report in a JSON array triggers a separate event and log line. The byte limit
  bounds an individual request, but the number of events has no separate limit. Consider a
  maximum event count or aggregation for excess reports, while retaining useful diagnostics.
  [Intake guard](../../app/controllers/concerns/csp_violation_report.rb),
  [array processing](../../app/services/csp_violation_report_intake.rb#L70),
  [logging subscriber](../../app/subscribers/csp_violation_subscriber.rb).
- For readiness, Rails runs a fixed query on both the writing and reading roles of each configured
  database. On Visa App that is four checks per healthy readiness request. A timeout bounds the
  duration of the check. No application request budget or cached readiness result was identified
  for that path. The effect depends on access to the origin. The accepted policy assigns public
  blocking to the edge. Confirm that boundary before deciding whether a separate budget is useful
  for internal probes. [Database checks and profiles](../../app/services/health.rb),
  [readiness controller](../../app/controllers/visa/app/health/readinesses_controller.rb),
  [edge ownership](../../adr/internal-health-endpoint-edge-isolation.md).
- The reviewed sign-up, verification, OTP and resend routes refuse before queuing email or SMS.
  No active user-initiated password reset, invitation delivery, payment, LLM call, media/GIS
  processing or file upload was found in the routed surfaces. Queue and storage had no comparable
  public job-submission or upload API in that inventory. Existing delivery-policy tables describe
  both implemented and pending controls. When delivery reopens, compare initial send and resend
  across browser sessions, destinations and provider accounts, including failed and concurrent
  deliveries. No provider-wide cost ceiling was verified. [Route inventory](2026-11-18-security-review-authentication-and-authorization.md),
  [delivery accounting](../security/credential-abuse-rate-limits.md),
  [sign-in resend](2026-10-22-sign-in-otp-resend-limits.md),
  [telephone sign-up](2026-10-22-telephone-sign-up-delivery-limits.md),
  [confirmation resend](2026-10-22-sign-up-confirmation-resend-limits.md).

If any budget changes are selected, the useful evidence is the number of actual key fetches,
signature checks, queries, log events or delivery reservations under ordinary, concurrent and
backend-failure conditions. Application limits, edge settings and provider quotas have separate
owners and can fail independently.
