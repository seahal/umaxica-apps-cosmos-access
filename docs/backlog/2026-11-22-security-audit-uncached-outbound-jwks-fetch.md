# Uncached outbound JWKS fetches on unauthenticated inbound endpoints

Status: Open for Apple notification JWKS retrieval. The Governance push-verifier finding closed
when the receiver was removed on 2026-11-23; no pull replacement was introduced.
Baseline: `eda79a9a2e3899f47aab3b547fb4e4d00a38e496` plus working tree.
Related: [`2026-11-18-security-review-request-budgets.md`](2026-11-18-security-review-request-budgets.md).

## Affected locations

- `app/adapters/external_authentication/apple_notification_jwks_cache.rb:23-28`, `38-55` (called by
  `app/controllers/auth/app/apple/notifications_controller.rb:37-60`,
  `AUTHENTICATION_MODE = :bare`)

## Observation

1. **Apple notification JWKS cache**: `AppleNotificationJwksCache#loader` executes
   `Rails.cache.delete(cache_key)` whenever `options[:kid_not_found] || options[:invalidate]` is
   set (line 25) and immediately performs a synchronous HTTPS GET to
   `https://appleid.apple.com/auth/keys` (up to 7s open+read timeout) with no negative `kid` cache
   or forced-refresh cooldown. In addition, `fetch_jwks` (lines 45-47) buffers the entire response
   body before checking `MAXIMUM_RESPONSE_BYTES` instead of enforcing the limit in
   `request.options.on_data`.

## Risk

Unauthenticated Apple notification requests carrying forged JWTs with unknown `kid` values can
trigger synchronous outbound HTTPS requests, thrash the shared JWKS cache entry, amplify upstream
traffic, and exhaust Puma worker threads (especially from distributed IPs that bypass per-IP rate
limits).

## Recommended remediation

- Add bounded positive caching, per-`kid` negative caching (matching
  `BaseRelyingPartyJwksClient::NEGATIVE_CACHE_TTL`), and a minimum forced-refresh cooldown to
  `AppleNotificationJwksCache`.
- Enforce `MAXIMUM_RESPONSE_BYTES` during streaming via `request.options.on_data` in
  `AppleNotificationJwksCache#fetch_jwks`.
