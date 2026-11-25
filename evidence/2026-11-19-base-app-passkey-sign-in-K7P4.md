# Base App passkey sign-in browser checkpoint

Access baseline `5fe8f007d`. Governance baseline `5941245f7`. Both development worktrees also
contained uncommitted changes. The shared Chrome host was unavailable. A separate browser run used
the repository's Playwright package and the installed Chromium headless shell. It started with a
fresh browser context and followed the configured development HTTPS origins.

| Stage                                                                                | Browser observation                                                      |
| ------------------------------------------------------------------------------------ | ------------------------------------------------------------------------ |
| Base App `GET /sign`                                                                 | 302, then 200                                                            |
| Base App `POST /sign`                                                                | 303                                                                      |
| Visa `GET /oauth/authorize`, then `GET /oauth/authorize/bootstrap`                   | 303, 303                                                                 |
| Auth `GET /ceremony_bindings`                                                        | 303                                                                      |
| Visa admission confirmation                                                          | 302, then 303                                                            |
| Auth `GET /ceremony_bindings`, then `GET /sign/in/passkey`                           | 303, 200. Passkey control present.                                       |
| Auth assertion submission, Visa result and token exchange, Base callback and session | Unverified. The isolated browser had no enrolled development credential. |

Reproduction used `node` with Playwright's `chromium.launch`, then opened `/sign` and clicked
Continue. Only navigation methods, status codes and redacted paths were collected. A fresh
`direnv exec . env SKIP_DB_PREPARE=1 bin/dev` in each repository collided with the existing Vite
listeners. The browser run used the already reachable development hosts.

## Follow-up on the existing development passkey

The manual browser reached Auth with HTTP 200. The page reported that WebAuthn was checking for a
passkey, and the verification button stayed disabled. The Access and Governance access logs showed
no verification POST, token POST or Base callback for this attempt. A separate Chromium run
confirmed that Auth invokes WebAuthn for the `auth.umaxica.app` RP ID with user verification
required.

After restoring the historical routes, Chromium reached `GET /sign/in/passkey/new` and received HTTP
200 for `POST /sign/in/passkey/options`. Authenticator verification and Base session finalization
remain open.

## Server-side success coverage

Access `adc3dc3f1` and Governance `53c461efd` were tested with the local worktrees.

- Access:
  `direnv exec . bin/rails test test/services/client_auth_passkey_authenticator_test.rb test/services/visa/app/oidc_authorization_result_finalizer_test.rb`.
  14 runs, 122 assertions, zero failures, errors or skips. Coverage includes a verified WebAuthn
  assertion with a test Governance adapter, Visa code issuance, and the Rails token endpoint's
  private-key assertion and DPoP nonce retry.
- Governance:
  `direnv exec . bin/rails test test/integration/base_fapi_browser_entry_test.rb test/operations/base_fapi_login_exchange_operation_test.rb test/operations/base_fapi_login_finalizer_test.rb`.
  12 runs, 107 assertions, zero failures, errors or skips. Coverage includes exchange, attempt
  completion and the RP session cookie with the token exchange supplied by the test.

The development access logs still show no passkey verification POST or token exchange POST. The
observed Base callback redirects belong to cancellation. The server tests establish the individual
success stages with test inputs. A registered passkey used from the development browser is still
needed to verify the live sequence across both services.

## Manual retry after route restoration

The next observed Base App attempt reached Visa PAR (201), then the Auth method chooser (200). It
then took the cancellation path. Auth cancellation, Visa cancellation and the Base callback each
returned 303. The Base interruption page returned 200 after region normalization. No passkey
verification POST or token exchange POST followed in either development access log during
monitoring.

## Base form origin failure

The user reported a Rails InvalidCrossOriginRequest. The development access log identified the
failure at Base POST /sign (422), before Auth. The in-progress standalone layout set a no-referrer
meta policy, which made the form origin null. Base entry and Auth form pages now use same-origin
referrer policy. The local standalone layout follows the response header. That layout is part of the
existing uncommitted UI work and is outside the scoped commits.

Chromium loaded the updated policy, submitted Base POST /sign with its own origin, then completed
the Auth cancellation callback and reached Auth again after starting a new attempt. The tests for
Access and Governance passed with 5 and 17 runs respectively. Origin and CSRF validation stayed
enabled.
