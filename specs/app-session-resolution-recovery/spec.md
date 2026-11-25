# App session-limit recovery

Status: implementing

An abandoned Visa session selection must leave the account able to sign in again. This change
continues [Base App FAPI sign-in](../base-app-fapi-login/spec.md) and reuses its existing
authorization, browser binding, and session-limit controls.

- AC-1: A fresh verified App authorization replaces an unexpired pending selection for the same
  subject. The previous authorization and selection become terminal together, and its stale page
  cannot stop a root or issue a code. Concurrent decisions serialize under the App subject lock.
- AC-2: Visa logs a stable refusal reason, realm, and transaction reference digest. Registered OAuth
  callbacks continue to receive the standard error.
- AC-3: App users can recover from replaced or unavailable session selections and from Base's
  sign-in interruption using the server-rendered flow.
- AC-4: Verify the complete abandonment and recovery flow in development at phone, tablet, and
  desktop widths, and record outstanding operational findings on retained roots separately.
