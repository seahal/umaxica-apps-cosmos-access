# DBSC Is Used Only for Authentication Refresh Tokens

## Status

Accepted (2026-11-05, owner decision).

Amended 2026-11-10 (owner): DBSC will be implemented to completion within this scope. A Windows
environment with a TPM has been prepared for testing it; completion is scheduled after the Cosmos
cross-repository connection works. Verification experiments and accepted risks:
`docs/backlog/2026-11-10-dbsc-verification-experiments.md`.

Amended 2026-11-22 (owner): DBSC is a required capability applied as progressive enhancement. A
browser that supports DBSC uses it; a browser that does not, or that never completes registration,
keeps the behavior of an unbound session, and DBSC is never a precondition for signing in or using
the site. No environment variable, credential, feature flag or setting disables DBSC.
Implementation: `specs/visa-dbsc-completion/spec.md`.

## Context

Device Bound Session Credentials (DBSC) bind a browser session to a key held by the device (for
example a TPM), so a copied cookie cannot be refreshed on another device.

The repository has used DBSC in two places: the authentication sessions (Visa OP login sessions,
advertised by `AuthenticationBase#issue_dbsc_registration_header_for` at committed sign-in and at
refresh) and Preference (`preference_dbsc` and its refresh path). The Preference reassessment
(`adr/preference-tld-sharing-and-jwt-lifecycle-reassessment.md`, Proposed — Decision Deferred)
favors retiring Preference DBSC but did not decide it.

Preference values are display and consent settings, not authentication or authorization authority.
Binding them adds a second DBSC lifecycle, endpoint and failure path without protecting any
credential that grants access.

## Decision

DBSC is used only for the refresh tokens of the authentication and authorization system:

- the OP (Visa) login sessions, APP and ORG;
- the RP local sessions when they adopt DBSC (Base APP and ORG; tracked in
  `plans/backlog/visa-dbsc-registration-csrf.md`).

For those sessions, once a session is DBSC-bound, every refresh verifies the DBSC proof and a
failure refuses the refresh and revokes the session. Whether a session is bound is decided by its
recorded binding, never by the request.

### Visa root ownership and refresh proof (2026-11-22)

The Visa root records binding authority in each realm. Browser DBSC registration and renewal verify
a purpose-specific stored challenge and the corresponding key before issuing a fresh bound cookie.
Ordinary browser token refresh verifies the current unexpired cookie secret by digest before
rotating the refresh token. A missing, stale or invalid bound cookie refuses the refresh and revokes
the root. Root replacement preserves the binding and expiry. Device Session continues to own the
stable session identity and current-root pointer, and its historical DBSC columns are retained.

The session-token exception applies to same-origin DBSC requests after Rails verifies origin and
Fetch Metadata. Issuing or replacing a bound cookie requires a valid proof. The initial renewal
probe can return a 403 challenge for the browser to sign. This exception applies to the Visa DBSC
endpoint. At the time of this decision, the separate browser token refresh endpoint retained its
session-token requirement.

### Visa browser token route retirement (2026-11-27)

Visa APP and ORG retire the standalone token status and refresh routes without aliases. Browser
session resolution can rotate and revalidate credentials when only the refresh cookie is present.
This does not extend the DBSC session-token exception to other requests or change the binding
checks. `POST /dbsc/session` remains the browser's registration and bound-cookie renewal endpoint.
See the [retirement spec](../specs/visa-browser-token-route-retirement/spec.md).

Preference does not use DBSC. No Preference cookie, token or refresh path is bound by DBSC, and no
Preference surface advertises DBSC registration.

## Consequences

- Existing Preference DBSC code, cookies, columns and reference rows become retirement targets. This
  ADR decides the end state only; the removal, its migration and any data handling need their own
  reviewed change under the migration rules.
- The Preference reassessment ADR stays Proposed for its other questions; on DBSC it is resolved by
  this record.
- Statements in older ADRs that describe Preference DBSC as current
  (`adr/session-token-hardening-baseline.md`,
  `adr/preference-browser-transport-family-capability.md`,
  `adr/credential-response-nondisclosure.md`, `adr/preference-visa-writer-boundary.md`) describe the
  current code, not the intended end state, until the removal lands.
- [Device Session, DBSC, and Device ID Boundary](device-session-dbsc-device-id-boundary.md) records
  the corresponding Visa ownership amendment.
