# Local Email OTP cancellation through Visa

- Access HEAD: `77701492ce349917d961d744925643fc428fc4b0`.
- Cockpit HEAD: `987bf8f96c19e28f57c9b928bad0dc4e503b77a0`.
- Jump HEAD: `ba58523f7ac80acbeb9cbcfc6a8ed3e9a1f66de5`.
- Used the three local working trees with the dedicated registration harness
  and verified test databases. The existing browser harness and key guards
  were unchanged.
- `bash scripts/registration-e2e/run.sh ../umaxica-apps-cosmos-cockpit email ../umaxica-apps-edge-jump cancel`
  opened Email Sign Up, started the OTP phase and submitted the actual
  cancellation popover in the same Chromium context.
- Auth's method-override DELETE returned 303 to Visa `/oidc/cancellation`.
  Visa returned 303 to the RP OIDC callback with `access_denied`, and the
  RP interruption page returned 200. The Auth locator cookie was removed.
- Browser Back reached the original OTP history entry and received HTTP 422
  without the OTP form. Direct navigation to the same original signed URL also
  received 422 without the OTP form. Direct navigation to `/sign/up` received 410.
- The database check matched the canceled OIDC transaction, Auth ceremony,
  Email sign-up flow and pending Email OTP. There was no session reference
  on the canceled authorization.
- Ruby, Node and Bash syntax checks and `git diff --check` passed.
- Re-ran cancellation with Chromium's Back/Forward Cache available instead
  of Playwright's default disabling flag. Back still fetched the old URL
  and received the same refusal.
- Re-ran the normal Email scenario without the cancel argument. Governance
  completion still reached the RP dashboard and issued the Visa root with
  matching authentication epoch 0.
