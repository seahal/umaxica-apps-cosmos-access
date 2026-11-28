# Device Bound Session Credentials (DBSC)

> Auth owns current APP/ORG credential ceremonies, and Visa owns local session and token authority.
> External relying parties own their browser sessions and callback endpoints in their own
> repositories. Former Base RP and COM session routes are not current Access surfaces; retained DBSC
> models remain subject to the deferred model/database report.

This document covers authentication-token DBSC only. Preference DBSC and Preference refresh
credentials are retired; see [Preference architecture](preference.md). Their removal does not change
authentication-token DBSC or refresh behavior.

## Specification

The DBSC implementation in this application is based on the W3C Web Application Security Working
Group specification:

- **W3C DBSC Specification**: <https://w3c.github.io/webappsec-dbsc/>

## Purpose

DBSC binds session cookies to a device-specific key pair. Even if a session cookie is stolen, it
cannot be used on a different device because the server requires proof-of-possession of the private
key that is bound to the session.

## Implementation

The server-side DBSC implementation lives in flat `app/services/dbsc_*.rb` files:

| File                                        | Purpose                                               |
| ------------------------------------------- | ----------------------------------------------------- |
| `app/services/dbsc_registration_service.rb` | Registers a device key pair and binds it to a session |
| `app/services/dbsc_verification_service.rb` | Verifies device proof-of-possession on requests       |
| `app/services/dbsc_record_adapter.rb`       | Persistence adapter for DBSC state                    |

Visa's App and Org roots (`client_tokens` and `operator_tokens`) own the binding method, status,
public key and DBSC session identifier. Each realm stores one bound-cookie credential row per root.
It contains a SHA3-384 digest of a fresh 256-bit secret and its expiry. The cookie and its stored
credential expire at the earlier of ten minutes after issuance and the root's absolute expiry. A
successful registration returns the session identifier. The identifier carries no authority to
refresh.

Visa offers registration when sign-in completes with an unbound root. The offer is progressive
enhancement. Browsers can ignore it or fail registration and continue as unbound sessions. A root
that already holds a binding returns `already_bound` (422) for repeat registration and keeps its key
and credential. Key loss requires a new sign-in. Availability follows browser support and the
recorded root binding.

Each root has separate registration and renewal challenge rows. A successful proof consumes its
challenge in the same transaction as the corresponding write. Challenges expire after five minutes
and are invalid at the expiry instant. Browser-driven renewal verifies the stored key and updates
the cookie secret. Ordinary browser token refresh checks the current unexpired cookie against the
stored digest. A failed check refuses the refresh and revokes the root. Rotation and full
reauthentication carry the binding and existing credential to the replacement root.

Device Session owns the stable session identity, refresh family, and current root pointer. Visa uses
the root's binding for refresh decisions. The historical Device Session DBSC columns are retained in
the schema.

## HTTP Header Boundary

The header syntax follows sections 9.1–9.4 of the
[W3C DBSC Editor's Draft](https://w3c.github.io/webappsec-dbsc/) inspected on 2026-10-22 (draft
dated 2026-09-08), and [RFC 9651](https://www.rfc-editor.org/rfc/rfc9651.html). This is a draft
protocol; the checks below establish server behavior, not browser interoperability.

`DbscHeaderParser` accepts a quoted Structured Field String, decodes escaped quotes and backslashes,
and ignores syntactically valid item parameters. It rejects unquoted values, malformed escapes,
control characters, non-ASCII strings, lists and trailing input. Controllers parse HTTP fields
exactly once. The registration/verification services and `DbscProofVerifier` receive decoded
strings, not HTTP field syntax.

The DBSC renewal endpoint compares the decoded identifier with the existing record before issuing a
challenge. A missing record returns 401, malformed identifier syntax returns 400, and an unknown or
unregistered identifier returns 403 without changing the challenge or setting a cookie.
`Sec-Secure-Session-Id` is preferred over existing alternate field names. `DbscHeaderSerializer`
quotes and escapes every registration/challenge string separately; the challenge response uses the
stored identifier. Valid challenge responses remain 403.

DBSC operational logs contain fixed event names and request paths, never session identifiers,
proofs, challenges or their prefixes. Proof `iat` values are type-checked and compared as numeric
epoch seconds before they can cause an out-of-range time conversion.

## Browser Requests and Verification

`POST /dbsc/session` is the App and Org endpoint for registration and renewal. It retains Rails'
Origin and Fetch Metadata checks. A same-origin browser request can proceed without a Rails session
token. Registration and renewal still require the matching DBSC proof before writing the binding or
issuing a cookie. A same-origin renewal probe without proof can receive a 403 with a renewal
challenge for a signed retry. Cross-site requests are refused before DBSC state changes. The CSRF
invariant restricts this exception to the App and Org DBSC controllers.

### Development cutover

App and Org advertise `/dbsc/session` and return the realm-local endpoint URL as `refresh_url`. The
verifier requires that exact endpoint URL as the audience, excluding query and fragment. The owner
approved an immediate development cutover. Browsers that had cached the former `/edge/v0/token/dbsc`
refresh URL must sign in with a fresh browser session to register again. There is no redirect or
compatibility route.

Visa APP and ORG have no browser token status or explicit token refresh endpoint. On an OP request
that resolves the browser session, a missing access credential and a presented refresh cookie
trigger server-side rotation. Visa validates the existing refresh credential and its recorded
binding, then verifies the newly issued access credential before using the replacement root. An
unbound replacement root receives a new registration offer. Browser-driven DBSC renewal updates only
the device-bound cookie. RP browser sessions and OAuth refresh grants remain separate.

Request tests cover the Visa server contract. Windows Chrome with a TPM and the end-to-end RP flow
are pending. The verifier requires the exact endpoint audience and accepts a proof whose `iat` claim
is absent. A present `iat` must satisfy the existing numeric and time-window checks. The stored
challenge expiry, purpose, single-use consumption and signature verification apply to both forms. A
Chromium build that omits `aud` still receives a refusal.
[Chromium implementation change](https://chromium.googlesource.com/chromium/src/+/05faee9f3db5b47a9108746d1571c111de0013ea%5E%21/)
[Owner verification experiments](../backlog/2026-11-10-dbsc-verification-experiments.md)

## Relationship to DPoP

DBSC and DPoP (RFC 9449) serve similar purposes (proof-of-possession) but target different flows:

| Mechanism | Flow                                | Binding target                     |
| --------- | ----------------------------------- | ---------------------------------- |
| DBSC      | Browser cookie-based sessions       | Session cookie bound to device key |
| DPoP      | API access via Authorization header | Access token bound to client key   |

DBSC is the active browser-session binding mechanism. DPoP remains available for
Authorization-header token binding where an explicitly reviewed flow chooses it.

## VisitorAccount Token Strategy

See `docs/architecture/dpop.md` § VisitorAccount Token Strategy for the full matrix of token
transport and binding mechanisms across all client types (Rails HTML, Next.js, iOS / Android).

## Related

- `docs/architecture/dpop.md` — DPoP specification, implementation, and client token strategy
- `adr/engine-isolate-namespace-adoption.md` — engine architecture
- GitHub #731 — DPoP server-side support
- GitHub #733 — OIDC standard endpoints
