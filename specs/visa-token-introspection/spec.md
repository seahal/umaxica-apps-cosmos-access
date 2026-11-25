# Visa token introspection

Status: verified locally. The owner requested RFC 7662 introspection for both Visa realms on
2026-11-20. This implements item 4 of the
[standards-only OP ADR](../../adr/standards-only-op-and-library-based-rps.md#transitional-mechanism-visa-session_status-owner-2026-11-20).

- AC-1: App and Org accept form-encoded POSTs to `/oauth/introspect` using the token endpoint's
  private-key JWT verifier. The audience is the exact issuer string and a proprietary payload `typ`
  is unnecessary. Missing or rejected authentication returns 401.
- AC-2: A valid access token or current refresh credential is introspectable only by its registered
  client, on its own realm. An optional hint cannot change the result. An inactive, malformed,
  unrelated or unknown token returns exactly `{"active":false}`. Active responses report only facts
  backed by the access JWT or the persisted refresh grant and its live root.
- AC-3: The controls used by the token endpoint protect introspection. Responses are non-cacheable.
  Discovery advertises the same-realm endpoint and private-key JWT authentication.
- AC-4: The existing `session_status` endpoint remains available until the RP migration. No database
  schema, refresh issuance policy or logout behavior changes in this phase.

## Verification

The
[introspection request tests](../../test/controllers/visa/oauth_introspections_controller_test.rb)
exercise AC-1 through AC-3 for both realms. The local Rails run covering those requests, assertion
verification, token exchange and rate limits, issuer URLs, and the body-size middleware passed 64
tests and 336 assertions. A broader run reproduced the baseline failures in the revocation FQDN
response test, the malformed ceremony continuation expectation and two no-store inventory
assertions. AC-4 retains the existing status controller and route. Deployment and the Base client
switch are separate work.
