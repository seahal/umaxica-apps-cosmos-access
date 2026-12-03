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

Each root has separate registration and renewal challenge rows. Visa uses the registration challenge
to identify the root because the browser returns it in the signed proof's `jti` even when a
cross-site sign-in redirect causes the browser to withhold Strict root cookies. The value contains a
realm-local root locator and a 256-bit random nonce. Visa stores only the SHA-256 digest of the full
value in the registration row. The locator selects the row to check. Under the device and root
locks, Visa requires an active root, a usable device, and a current refresh pointer naming the root.
Any presented access or refresh cookie must independently resolve to that same root, and a presented
DBSC cookie must match its current credential. The proof's exact audience, expiry and signature
checks still apply.

The draft defines `jti` as the returned challenge. Chromium uses the challenge in its registration
proof. This uses the existing proof field and avoids a second credential in an `Authorization`
header.
[W3C DBSC Editor's Draft, §9.10](https://w3c.github.io/webappsec-dbsc/#dbsc-proof-jwt-syntax)
[Chromium registration proof generation](https://chromium.googlesource.com/chromium/src/net/+/6bb4208243705f61d2c1eeda81525cbec1fa564f/device_bound_sessions/session_binding_utils.cc#95)

A successful proof consumes its challenge in the same transaction as the corresponding write. An
outstanding registration offer from before the digest cutover expires at its original expiry. A
newly issued offer uses the digest format. Challenges expire after five minutes and are invalid at
the expiry instant. Browser-driven renewal verifies the stored key and updates the cookie secret.
Ordinary browser token refresh checks the current unexpired cookie against the stored digest. A
secret mismatch refuses the refresh and revokes the root. A missing or expired cookie refuses the
refresh and requires a new sign-in or DBSC challenge, and leaves the root usable. Rotation and full
reauthentication carry the binding and existing credential, including its `expires_at`, to the
replacement root. Rotation does not extend the cookie lifetime.

Device Session owns the stable session identity, refresh family, and current root pointer. Visa uses
the root's binding for refresh decisions. The historical Device Session DBSC columns are retained in
the schema.

## HTTP Header Boundary

The header syntax follows sections 9.1–9.4 of the
[W3C DBSC Editor's Draft](https://w3c.github.io/webappsec-dbsc/) inspected on 2026-10-22 (draft
dated 2026-09-08), and [RFC 9651](https://www.rfc-editor.org/rfc/rfc9651.html). This is a draft
protocol; the checks below establish server behavior, not browser interoperability.

`DbscHeaderParser` accepts a quoted Structured Field String, decodes escaped quotes and backslashes,
and ignores syntactically valid item parameters. It rejects malformed escapes, control characters,
non-ASCII strings, lists and trailing input. Because Chromium 155 and later send both fields
unquoted, `Secure-Session-Response` also accepts a bare compact JWS, and `Sec-Secure-Session-Id`
also accepts a bare 32-character base64url identifier, the shape Visa issues. Bare values take no
parameters. Other unquoted values are rejected. Controllers parse HTTP fields exactly once. The
registration/verification services and `DbscProofVerifier` receive decoded strings, not HTTP field
syntax.

The DBSC renewal endpoint compares the decoded identifier with the existing record before issuing a
challenge. A missing record returns 401 and malformed identifier syntax returns 400. When a usable
root has no DBSC binding or the presented identifier differs from its stored identifier, Visa
returns HTTP 200 with `continue: false` and the presented identifier as `session_identifier`.
Chromium validates that identifier against the browser session being refreshed before honoring the
termination directive. No challenge, cookie or binding changes.
[W3C DBSC Editor's Draft, §§8.9 and 9.6](https://w3c.github.io/webappsec-dbsc/#create-session)
[Chromium session instruction parser](https://raw.githubusercontent.com/chromium/chromium/main/net/device_bound_sessions/session_json_utils.cc)
`Sec-Secure-Session-Id` is preferred over existing alternate field names. `DbscHeaderSerializer`
quotes and escapes every registration/challenge string separately; the challenge response uses the
stored identifier. Valid challenge responses remain 403.

DBSC operational logs use `dbsc.registration.refused` or `dbsc.verification.refused` and a fixed
`error_code` for refusals, including CSRF refusal, stale session termination and a missing proof
that requires a 403 challenge. Logs omit cookies, identifiers, proofs and challenges. Proof `iat`
values are type-checked and compared as numeric epoch seconds before they can cause an out-of-range
time conversion.

## Browser Requests and Verification

`POST /dbsc/session` is the App and Org endpoint for registration and renewal. It retains Rails'
Origin and Fetch Metadata checks. A same-origin browser request can proceed without a Rails session
token. Registration and renewal still require the matching DBSC proof before writing the binding or
issuing a cookie. Root cookies retain `SameSite=Strict`. A same-origin renewal probe without proof
can receive a 403 with a renewal challenge for a signed retry. Cross-site requests are refused
before DBSC state changes. The CSRF invariant restricts this exception to the App and Org DBSC
controllers.

The registration response declares the bound cookie's attributes (`credentials[].attributes`). They
are derived from the same cookie options that set the cookie, so `Secure` follows the request
(production or any HTTPS request) on both sides. Chromium accepts a renewed cookie as the bound
credential only when the two agree. On 2026-11-30 (UTC) development declared no `Secure` while the
HTTPS cookie was `Secure`, and Chromium 158 repeated renewal seven times within one second after
each `204`.

### Development cutover

App and Org advertise `/dbsc/session` and return the realm-local endpoint URL as `refresh_url`. The
verifier requires that exact endpoint URL whenever a proof carries an audience, excluding query and
fragment. The owner approved an immediate development cutover. Browsers that had cached the former
`/edge/v0/token/dbsc` refresh URL must sign in with a fresh browser session to register again. There
is no redirect or compatibility route.

Visa APP and ORG have no browser token status or explicit token refresh endpoint. On an OP request
that resolves the browser session, a missing access credential and a presented refresh cookie
trigger server-side rotation. Visa validates the existing refresh credential and its recorded
binding, then verifies the newly issued access credential before using the replacement root. An
unbound replacement root receives a new registration offer. Browser-driven DBSC renewal updates only
the device-bound cookie. RP browser sessions and OAuth refresh grants remain separate.

Request tests cover the Visa server contract. Windows Chrome with a TPM and the end-to-end RP flow
are pending. A proof may omit `aud`: the DBSC Editor's Draft (2026-11-09, "DBSC Proof JWT Syntax")
requires only `jti` (and `authorization` when the registration header carries one) and never defines
`aud`, and Chromium 158 with DBSC enabled omits it. A present `aud` must be a non-empty string equal
to the endpoint URL (`invalid_audience`, `audience_mismatch`). The server-issued, single-use
challenge already binds a proof to one root, purpose and realm endpoint. The verifier accepts a
proof whose `iat` claim is absent. A present `iat` must satisfy the existing numeric and time-window
checks. The stored challenge expiry, purpose, single-use consumption and signature verification
apply to both forms. Until 2026-12-01 a proof without `aud` was refused, so DBSC never registered in
that Chromium mode.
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
