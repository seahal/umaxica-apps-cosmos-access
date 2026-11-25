# Base App email registration wiring

Access and Governance connect the approved registration through the existing Auth email, OTP,
birthdate, answer and cancellation routes and the historical Base ceremony confirmation route. H1
carries encrypted claims through Jump. H3 remains an explicit browser form submission with the short
reference, the encrypted credential envelope, exact Auth Origin, and the bound registration cookie.
Governance verifies the signed ceremony against the path identifier.

An initial Chromium request to the old email entry failed because the shared session concern
resolved the admission controller in the wrong namespace. After qualifying the constant, Chromium
reached an enabled email input at GET /sign/up/email/new with POST /sign/up/email as its action. No
email was sent in this check.

A 254-byte synthetic address was measured with the configured development keys. The historical
confirmation URL was 2053 characters with the full ceremony identifier in the path, exceeding Jump's
2048-character ceiling. With its first 22 characters in the path, the measured destination was 2032
characters and the Jump token was 3624 bytes. The full random ceremony identifier remains inside the
authenticated envelope, and the path prefix is checked after cryptographic verification. No secret
or token was logged in this evidence.

The targeted Rails tests passed in Access (10 runs, 291 assertions) and Governance (123 runs, 766
assertions), including cases for OTP generation and stale delivery, Jump return scope, H3 rejection,
retry and cancellation. Governance route ownership resolves to rp-base-app-ww. The existing
app_registration_available gate was missing from the registry. It is now declared as fail-closed and
its development setting remains off.

Live SES reception, browser passkey enrollment and H3 completion, Base session finalization and
sign-in with the enrolled passkey remain unverified.

## H3 endpoint completion test

Governance `db62c1324` adds a request test against the historical confirmation POST. A wrong path
binding leaves the account and credential tables unchanged. With the matching path, Auth origin,
registration cookie and test-supplied verified H3 result, Governance creates one account and
credential record, completes the registration, and produces a signed H4 for the Auth email guard.
The test substitutes H3 cryptographic verification and Jump transport. The H3 request, commit,
retry, and cancellation suite passed with 5 runs and 48 assertions. Live SES and WebAuthn
verification remain open.

## Auth OTP verification coverage

The Auth controller test exercised email submission, the existing OTP mail job's encrypted
arguments, and verification through the application with a test admission and queue. A valid code
advanced the bound Auth flow to the historical birthdate route. The operation test checked resend
and confirmed the accepted code could only be consumed once. Combined with the delivery guard test,
this was 3 runs and 30 assertions, with no failures. The queue stayed local and no message was sent
to SES.

## Auth H1 issuance coverage

The birthdate controller test starts with an email-verified Auth session and uses temporary RSA
keys. It exercises real H1 signing and encryption, checks the detached signature, decrypts the
envelope and checks its ceremony, address and birthdate bindings. The Jump transport and admission
lookup are substituted. The target is the historical Base confirmation URL and the Auth session
advances to awaiting H2 without retaining the email. The birthdate, OTP and Auth answer controller
tests passed with 4 runs and 30 assertions. This does not verify a live Jump traversal or SES
delivery.

## Auth signed answers coverage

A controller test verified PS256 H2 and H4 with a fixture public key. H2 stored the short H3
reference and advanced to the historical enrollment page. A signed H4 from a different registration
ceremony was refused without recording authentication evidence. The matching H4 recorded the passkey
and authentication epoch, cleared registration state, and redirected to the Visa handoff action. The
browser binding and intervening enrollment were supplied by the test. Auth answer tests passed with
3 runs and 20 assertions.

## Auth WebAuthn enrollment and H3 form coverage

The enrollment controller test used the WebAuthn library's fake authenticator with real attestation
verification and temporary keys. The verified enrollment rendered a native POST form to the
historical Base confirmation path using only the encrypted H3 envelope and short reference. It also
set strict-origin referrer policy and advanced Auth to awaiting H4. Browser admission was supplied
by the test. Result: 1 run, 10 assertions. This test exercises form production without submitting a
browser request to Governance.

## Historical email controls and Turnstile

Owner clarified that WebAuthn and Turnstile may use their required JavaScript. Navigation remains a
native browser action or a server redirect. Email entry shows the existing terms confirmation, Back,
and Cancel. The OTP screen has native Verify, Resend, and Cancel forms. Birthdate has native
confirmation and cancellation. After OTP issuance the flow offers cancellation instead of an
ordinary Back link, matching the historical one-way step.

The server requires Turnstile before initial issuance, resend, and verification, with the expected
host, action and ceremony binding. Missing tokens and provider unavailability refuse progression.
Chromium loaded the provider script and inserted the Turnstile response field on the old email
entry. It did not submit a challenge or send email. The targeted Auth tests passed, 11 runs and 313
assertions, including the no-token and unavailable-verifier cases.

## Queued OTP mail transport coverage

Running the existing OTP delivery jobs against Action Mailer's in-memory test transport delivered
exactly one message after a resend. The queued job for the superseded generation reached the
delivery guard and produced no delivery. The OTP and delivery guard tests passed with 3 runs and 22
assertions. SES was outside this test.
