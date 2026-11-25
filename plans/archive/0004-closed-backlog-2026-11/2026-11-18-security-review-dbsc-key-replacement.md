# DBSC key replacement on an already bound session

Archive note: closed and archived on 2026-11-23 (resolved 2026-11-22; Windows TPM verification remains in `docs/backlog/2026-11-10-dbsc-verification-experiments.md`).

Status: Resolved 2026-11-22 for key replacement. `DbscRegistrationService` refuses registration on an
already bound session (`already_bound`, HTTP 422) under the token row lock and leaves the stored key,
session identifier and status unchanged; the bound device still renews with its key. Replacement is
not offered: the server sends the registration header only to unbound sessions, and a device that
loses its key signs in again. Covered by `test/services/dbsc/registration_service_test.rb` and
`test/controllers/op_browser_session_request_test.rb` (App and Org). The completion work also separates the registration and renewal challenges and checks a
short-lived cookie secret by digest. The authenticated status response keeps the session
identifier as an identifier. Windows TPM behavior remains open.
[Visa DBSC verification](../../../evidence/2026-11-22-visa-dbsc-handoff-T4C8.md)

The following paragraphs describe the historical finding, originally deferred for owner review.
The [audit baseline](../../../docs/backlog/2026-11-18-security-review.md) records the revision and verification scope.

Device Bound Session Credentials (DBSC) tie an existing browser session to possession of a
private key. On App and Org, the request handler locks the device and root, checks that both
are usable and that the device still points at the root. Registration then verifies a proof
signed by the newly presented key and writes that key to the root. The write does not require
an empty binding or authorization from the existing key. Registration and renewal also use
the same stored challenge and endpoint audience. With authority for a live session and a
current challenge, this can replace the key on which later proof checks rely.
[HTTP admission and challenge handling](../../../app/controllers/concerns/sign_dbsc_registration_endpoint.rb#L18),
[registration write](../../../app/services/dbsc_registration_service.rb#L24),
[proof validation](../../../app/lib/dbsc_proof_verifier.rb#L71).

Ordinary bound-cookie renewal verifies the saved key. Existing tests cover a wrong refresh
verifier, stopped roots, first registration and an incorrect key during refresh. Those cases
do not establish authorization for replacing an existing key. No session takeover was exercised.
The authenticated status response also includes the DBSC session identifier. One branch of
browser refresh compares that identifier with a cookie, and devices marked DBSC-bound require
additional proof. Treat the identifier as visible to an authenticated client when deciding
what possession of the cookie proves. The audit found no anonymous disclosure of the value.
[Browser refresh and status payload](../../../app/controllers/concerns/op_browser_session_request.rb),
[App status response](../../../app/controllers/visa/app/edge/v0/token/checks_controller.rb),
[existing browser tests](../../../test/controllers/op_browser_session_request_test.rb).

## Decision for later

Decide whether a bound session can change keys and what authorizes that transition. If selected,
cover first registration, replacement with and without the chosen authorization, separation of
registration and refresh challenges, and competing registrations on the same session. A rejected
replacement should preserve the existing key and its owner's ability to renew. The
[DBSC architecture](../../../docs/architecture/dbsc.md) and
[browser verification backlog](../../../docs/backlog/2026-11-10-dbsc-verification-experiments.md) provide the protocol
and compatibility context.

## 2026-11-20 review follow-up

Static review of `79d4cc443aa8e1c771372bacd4fa5cc2ee91be9c` with local changes. Deployment reachability, runtime exploitation and remediation were unverified.

### DBSC key replacement

High priority, medium difficulty. Registration can overwrite an existing device key without approval from the previous key. The current checkout requires an active session and challenge. Require proof from the previous key or reauthentication under the session lock. [dbsc_registration_service.rb](../../../app/services/dbsc_registration_service.rb). [sign_dbsc_registration_endpoint.rb](../../../app/controllers/concerns/sign_dbsc_registration_endpoint.rb).
