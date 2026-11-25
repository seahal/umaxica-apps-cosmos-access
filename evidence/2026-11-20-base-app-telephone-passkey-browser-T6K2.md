# Base App telephone registration and passkey login

Access `893d5dcd9`, Governance `c5b142c1a`. The owner operated the browser against the development
environment.

- Telephone registration used the development SMS file provider. OTP confirmation and birthdate
  submission returned 303. Passkey options returned 200 and registration verification returned 303
  to Auth sign-in. Governance recorded `registration.completed`.
- The first sign-in with that passkey hit a COSE decoding error. Access `893d5dcd9` unwraps the
  transport encoding after verifying the signed record. The browser reused the same registered
  passkey after the fix.
- Sign-in passkey options returned 200, assertion submission returned 303, and the Auth handoff
  returned 303. Visa token exchange returned 400 on its first request and 200 on the retry. Base
  callback returned 303 and the authenticated dashboard returned 200. The owner confirmed the
  dashboard.
- The Access registration, record-format, and authentication regression tests passed with 8 runs, 45
  assertions, zero failures, and zero errors.
