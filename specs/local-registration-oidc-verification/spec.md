# Local registration OIDC verification

Status: verified

Use a separate, loopback-only test environment to exercise Governance registration,
Auth evidence recording and Visa root issuance in the same browser. Do not change
the existing Auth-only browser harness or use a live provider or account.

- AC-1: Route only the configured Auth App, Visa App and Base App HTTPS traffic,
  plus Jump for Email, to dedicated loopback listeners. Preserve TLS verification
  and surface identity. Keep the development-only H1 key guards intact.
- AC-2: Complete Telephone and Email registration in separate runs using a
  single browser context per run. For Email, use the real Jump implementation
  for both H1 and H2. Observe the Auth OIDC handoff and Visa root issuance
  without a Sign In page after registration.
- AC-3: Match the epoch in the Email Governance answer accepted by Auth to the
  completed Auth ceremony and Visa root. Record only non-sensitive observations.
- AC-4: Cancel Email and Telephone at the OTP step using the browser confirmation. Verify
  the Visa cancellation redirect and RP `access_denied`, then refuse Back
  and direct navigation with HTTP 410 for the same old phase binding. Confirm cancellation
  of the OTP, sign-up flow, Auth ceremony and OIDC transaction without a
  Visa root.
