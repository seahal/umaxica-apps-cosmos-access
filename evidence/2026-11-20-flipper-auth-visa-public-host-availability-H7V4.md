# Auth and Visa Flipper public host availability

- Date: 2026-11-20 (Asia/Tokyo).
- Environment: Access Cosmos development, through the public HTTPS hostnames.
- Access HEAD: `51db17c29c837b727f90d82b8bd9c63022b76b6b`. The running checkout included uncommitted changes in
  [the application middleware configuration](../config/application.rb) and
  [the host availability middleware](../lib/fqdn_availability_middleware.rb) that affected these results.

## Observed results

Each host flag started ON, was switched OFF individually, and was restored to ON. The owner
toggled the app flags in the Flipper UI. The org flags were toggled using a development Rails
runner, with restoration in an `ensure` block. Public HTTPS GET requests used curl with
`Accept: application/json`, `Cache-Control: no-cache`, and a unique query parameter.

| Public host | Flipper flag | Path | ON → OFF → restored ON |
| --- | --- | --- | --- |
| `auth.umaxica.app` | `fqdn_available_auth_service` | `/sign/in` | 400 → 503 → 400 |
| `auth.umaxica.app` | `fqdn_available_auth_service` | `/health` | 200 → 503 → 200 |
| `auth.umaxica.org` | `fqdn_available_auth_staff` | `/sign/in` | 400 → 503 → 400 |
| `auth.umaxica.org` | `fqdn_available_auth_staff` | `/health` | 200 → 503 → 200 |
| `visa.umaxica.app` | `fqdn_available_visa_service` | `/.well-known/openid-configuration` | 200 → 503 → 200 |
| `visa.umaxica.app` | `fqdn_available_visa_service` | `/health` | 200 → 503 → 200 |
| `visa.umaxica.org` | `fqdn_available_visa_staff` | `/.well-known/openid-configuration` | 200 → 503 → 200 |
| `visa.umaxica.org` | `fqdn_available_visa_staff` | `/health` | 200 → 503 → 200 |

While each flag was OFF, the equivalent paths on the other realm retained their ON responses.
Both app flags were restored by the owner and their public responses returned to baseline.
Both org flags were verified ON after restoration, and their public responses also returned to
baseline.

Auth `/sign/in` returned 400 on direct requests in the ON state. This check covers the public
host gate and recovery on the listed paths. End-to-end sign-in from Base and other paths at the
Cloudflare edge were outside the check.
