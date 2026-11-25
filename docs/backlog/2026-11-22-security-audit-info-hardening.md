# Security audit Info / defense-in-depth hardening items (2026-11-22)

Status: open (Info / hardening recommendations from 2026-11-22 security audit).
Baseline: `eda79a9a2e3899f47aab3b547fb4e4d00a38e496` plus working tree.

## 1. Use constant-time comparison for cryptographic and session identifiers

- `app/lib/dpop_proof_verifier.rb:109`: `payload["ath"] == expected_ath`
- `app/services/dbsc_verification_service.rb:25`: `registered_session_id == session_id`
- **Hardening**: Use `ActiveSupport::SecurityUtils.secure_compare` (after verifying equal byte
  length and non-empty strings).

## 2. Restrict `OidcClientAssertionJwt` `typ` header strictly to `TOKEN_TYPE`

- `app/values/oidc_client_assertion_jwt.rb:78` currently accepts `[nil, "JWT", "oidc-client-assertion+jwt"]`.
- **Hardening**: Once all registered clients emit `oidc-client-assertion+jwt`, restrict `typ`
  strictly to `TOKEN_TYPE` to prevent cross-JWT confusion if a client key is ever reused.

## 3. Enable `require_public_address: true` on fixed-host outbound HTTP clients outside local/dev

- `app/adapters/base_relying_party_jwks_client.rb:136-141`
- `app/services/client_auth_api_client.rb:62`
- `app/adapters/external_authentication/apple_notification_jwks_cache.rb:39-44`
- **Hardening**: Enable `require_public_address: true` in non-local environments (matching
  `OidcBackchannelLogoutClient` and `GovernanceRevocationCommandVerifier`) for defense in depth
  against DNS poisoning or rebinding.

## 4. Apply `sign_out_notice_cache_headers!` (`Referrer-Policy`) to logout confirmation/completion controllers

- `app/controllers/visa/app/oidc/logouts/confirmations_controller.rb`
- `app/controllers/visa/app/oidc/logouts/completions_controller.rb`
- `app/controllers/visa/org/oidc/logouts/confirmations_controller.rb`
- `app/controllers/visa/org/oidc/logouts/completions_controller.rb`
- **Hardening**: These controllers inherit `DefaultNoStore` (`Cache-Control: no-store`) but omit
  `after_action :sign_out_notice_cache_headers!`, leaving `Referrer-Policy: no-referrer` unset.
  Ensure consistent headers during/before the ERB migration.

## 5. Remove unused security-adjacent dependencies and includes

- `Gemfile:22`: `gem "rack-cors"` is loaded in production while `config/initializers/cors.rb` is
  entirely commented out.
- The two Visa Inertia layouts included `layouts/shared/cloudflare_turnstile_api` even though their
  OIDC logout screens did not use Turnstile. The layouts were removed on 2026-11-23; this finding is
  resolved by the Access Inertia removal.
- `.github/workflows/ci.yml:798`: runs `bun audit --audit-level=moderate` (ignoring `low`
  advisories), whereas `config/ci.rb:31` runs `bun audit` without a severity floor. Align CI if
  low-severity JS advisories should also surface.
