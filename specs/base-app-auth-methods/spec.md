# Base App FAPI authentication methods

## Scope and shared flow

Base App (`base-app-ww`) provides a neutral Continue form. Auth opens in sign-in mode. The Create
account and Back to sign in controls are user-submitted, CSRF-protected forms. A switch uses an
authorized transition of the same browser-bound Visa transaction and Auth admission. Base sends no
`prompt=create`, sign-up intent or screen hint. A live App RP session at `POST /sign` receives
localized plain 403 with no-store, without a redirect or a new admission. Org and step-up are
outside this work.

The outer flow is Base → Visa → Auth → Visa → Base, using authenticated PAR, code + PKCE S256,
private_key_jwt, DPoP and issuer validation. Credential interactions stay in the authorized Auth
admission. Only a verified successful ceremony can create a result for Visa, and only Visa's
browser-bound result may issue a code. Base commits its session after the existing slot, state,
issuer, nonce, token and SID checks. Keep the current 303, cookie, concurrency and revocation rules.
Never include a credential in a redirect. Enable scripts only for WebAuthn where a passkey is used
and Turnstile where the ceremony requires it. The WebAuthn form requires an explicit submit. Auth
handles provider browser returns before completing the admission.

## Governance interface

Governance owns account identifiers, account state, credentials and provider links. Auth verifies
the credential or provider proof. Email, Google and Apple sign-up carry encrypted H1 and signed H2
through the browser using Jump. These handoffs have a 120-second lifetime and bind the answer to the
registration attempt. Telephone registration and sign-in credential checks use the existing
Governance `POST /api/v0/client-authentication-proof` endpoint. Machine requests and responses are
PS256 signed, expire after 60 seconds and bind the response to the exact operation and request ID.
Neither transport extends the Auth admission or registration deadline. Never put raw addresses, OTPs
or secret material in browser navigation URLs. Credential ownership follows the
[Access ownership ADR](../../adr/access-is-a-pure-openid-provider.md).

| Method                   | Auth screen and proof                                                               | Governance lookup or write                                                                                                                                                                                                                                |
| ------------------------ | ----------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Email sign up            | Create account → email → verify email code → birthdate → sign in                    | Encrypted H1 via Jump creates the account in Governance. Auth verifies signed H2 and returns to sign-in without recording authentication.                                                                                                                 |
| Email sign in            | Sign in → email → verify email code                                                 | Look up the verified address and login permission; confirm the current subject and authentication epoch before result issuance. Do not create an account.                                                                                                 |
| Passkey sign in          | Sign in → use passkey                                                               | Reuse the existing signed credential lookup and authorization check, then verify the assertion in Auth.                                                                                                                                                   |
| Passkey addition         | Existing-account registration ceremony                                              | Verify signed consent and authorization for the current subject. Store the Auth-signed public credential record in Governance and require its signed acknowledgement. Keep this distinct from step-up; resolve the admission contract before exposing it. |
| Telephone sign up        | Create account → telephone → verify SMS code → birthdate → enroll passkey → sign in | Start a pending registration with the verified telephone identifier. Finalize it with the signed WebAuthn credential record.                                                                                                                              |
| Google and Apple sign up | Create account → provider → confirm registration and enter birthdate in Auth        | Verify provider proof in Auth. Query by provider issuer and subject; use the registration contract to bind the verified provider link. Never silently attach a link by matching email.                                                                    |
| Google and Apple sign in | Sign in → provider                                                                  | Look up the existing link by provider issuer and subject and confirm login permission; no account or link creation.                                                                                                                                       |
| Secret phrase sign in    | Sign in → Secret → account identifier and Secret                 | Governance's App Secret ADR defines the 32-character Base58 single-use credential for normal sign-in. Use the approved identifier-first verification and single-use claim contract.                                                               |

Provider callbacks retain their existing Auth host and paths:
`https://auth.umaxica.app/social/google/callback` and
`https://auth.umaxica.app/social/apple/callback`. Pin each provider's OAuth client and validate
provider state, issuer, audience, and nonce as applicable. Confirm the registered callback method
and provider settings before activation. A new provider registration, external contract, cost or
production change requires a separate decision.

## Abandoned registrations and delivery

Reuse Governance's pending-registration lifecycle. A verified identifier claim is pending for 30
minutes, bounded by the still-valid outer ceremony for login. No active account exists before
credential commit. Cancel ends the Auth admission first. For telephone sign-up, Auth then requests
cancellation on the existing signed API. Governance checks the registration, attempt and browser
binding before releasing a pending claim. If delivery fails, supersession or expiry releases the
claim. A completed account stays available for sign-in. Request-time expiry is authoritative; sweep
every five minutes and purge terminal registration rows after seven days, retaining the audit record
separately. A closed tab can let the pending claim expire. A signed acknowledgement lost after a
successful account commit can be retrieved by retrying the same operation; if the outer login
expired, retain the account and guide the user to sign in. Confirm the scheduled sweep is actually
wired.

Reserve rate-limit capacity before enqueue or send. Apply IP, identifier and flow budgets, including
across newly opened flows. Serialize code verification and consumption, enforce expiry and retry
limits, and use generic responses for unknown or ineligible accounts. Introduce no sender, contract,
or production settings by assumption. Use SES for email and SNS for SMS where configured.
Distinguish local test delivery from an actual provider delivery. Use the existing October 22
[email delivery](../../docs/backlog/2026-10-22-email-sign-up-delivery-limits.md),
[sign-up resend](../../docs/backlog/2026-10-22-sign-up-confirmation-resend-limits.md),
[sign-in resend](../../docs/backlog/2026-10-22-sign-in-otp-resend-limits.md), and
[telephone delivery](../../docs/backlog/2026-10-22-telephone-sign-up-delivery-limits.md) records.
For Base App email signup, reuse the existing limits and SES configuration. Deferred quotas remain
backlog items.

## Email sign-up owner decision

Email sign-up uses email confirmation and birthdate. Governance creates the account atomically at
H1. Auth verifies signed H2 against the admitted ceremony and sends the browser back to the sign-in
chooser. A separate successful sign-in is required to create a Base session. An interrupted H2
return leaves an already committed account available for sign-in.

## Acceptance and implementation order

Validate existing passkey sign-in and deliver App sign-up in the owner-specified order of email,
Google, Apple and telephone. Continue independent work while delivery or provider verification is
blocked. Confirm standalone passkey addition once its admission is approved and Secret once its
cross-repository contract is approved.

- Email sign-up: a valid code and birthdate allow one H1 commit. A bound signed H2 returns to a
  separate sign-in without recording authentication or creating a Base session. Invalid, expired or
  exhausted codes and aborts before commit produce no account or session.
- Telephone sign-up: verified delivery unlocks only the bound ceremony. Account creation requires a
  verified passkey, and a separate SMS OTP sign-in is unsupported.
- Email sign-in: a valid single-use code authenticates the existing subject; wrong, expired or
  replayed codes and throttled resends produce no session.
- Passkey: a valid assertion completes the existing-account login; invalid challenges fail.
  Enrollment requires an acknowledged signed record.
- Google and Apple: exercise sign-up and sign-in separately for each provider; denied, altered,
  replayed and unlinked sign-in paths create no Base session.
- Secret phrase: after approval test the selected credential's valid, invalid, expired and revoked
  cases and its agreed session restrictions.
- For every method test Governance outage, interrupted navigation, and RP session issuance through
  the full browser route. Run targeted Rails tests in both repositories and record commit IDs,
  commands, and sanitized stage results in evidence. Make local commits per method.

### Browser verification status

- Verified through the expected end screen in development: email sign-up with file delivery and App
  passkey sign-in through Base session establishment with a virtual authenticator.
- Verified through the authorization redirect: Google and Apple sign-up and sign-in. Each provider
  still requires an actual account round trip.
- Verified through the Auth entry screen: email OTP sign-in and telephone sign-up. Confirm delivery
  and the remaining browser steps before marking either complete.
- Secret sign-in's identifier-first contract is approved. The signed verification path is implemented.
  Reissuance and a complete browser round trip are pending.

### Secret sign-in

The owner approved reissuing previously issued Secrets and consuming each replacement on its first
successful verification. A later Base sign-in failure does not restore a consumed Secret.

#### Identifier-first verification (owner approved)

Retain the historical `GET /sign/in/secret/new` and `POST /sign/in/secret` and the account identifier
and Secret fields present at `308af3589`. Auth requires a live App admission, CSRF validation,
the existing availability and rate-limit checks, and Turnstile where the historical form requires
it. Send the identifier and case-sensitive 32-character Base58 Secret over TLS using the existing
signed machine API. Bind the request and response to the App admission and request ID. Exclude the
identifier and Secret from URLs, cookies, logs, and retained request metadata.

Governance resolves the identifier first, locks the Client and the affected credential, and
rechecks account eligibility, confirmation, expiry, and revocation. Verify the selected Client's
credential against its Argon2id hash and commit the claim and its source audit together before
acknowledging success. The signed acknowledgement returns the public subject and authentication
epoch. A timeout cannot reopen a committed claim. Secret authorizes normal sign-in only.

The previous global HMAC lookup proposal is withdrawn because the accepted
[App Secret ADR](../../adr/app-secret-phase1-rebuild.md) defines identifier-first sign-in and
Argon2id-only credential storage. The owner approved the identifier-first cross-repository integration.

## Email H1 confidentiality

The owner selected encrypted H1 through Jump. Auth sends encrypted H1 claims and a detached PS256
signature in the browser URL. Governance verifies that signature before decrypting with a separate
H1 recipient key. Keep both Jump size limits, and refuse oversize requests without sending
identifying claims through a fallback. See the
[H1 amendment](../../adr/sign-up-finalization-in-auth.md#base-app-email-h1-confidentiality-amendment).

## SES delivery for email signup

Auth queues the existing email OTP mailer after issuing the challenge. Before SMTP, the existing
send-time check validates the transaction, candidate, destination, code, generation and expiry
against the admitted Auth ceremony. A stale generation or ended ceremony refuses delivery.
Governance starts its registration work after email proof, at H1. This flow adds no delivery
permission exchange or quota.
