# Local registration through Visa issuance

- Access HEAD: `74fb23889174d30fb4ee2c61249a5975f142b777`.
- Cockpit HEAD at verification: `987bf8f96c19e28f57c9b928bad0dc4e503b77a0`.
- Verified the local working trees, including the existing Auth ceremony,
  Governance registration epoch and Visa issuance changes, plus the dedicated
  `scripts/registration-e2e/` harness.
- `bash scripts/registration-e2e/run.sh ../umaxica-apps-cosmos-cockpit`
  completed successfully after seeding Cockpit's test reference data.
- One Chromium context completed telephone OTP, birthdate and passkey enrollment.
  The registration submit, Auth handoff, Visa result and RP callback each returned
  303, and the RP dashboard returned 200. No Sign In page followed registration.
- The database check tied the completed Auth ceremony and finalized authorization
  transaction to a Visa root for the same subject. The root recorded passkey and
  authentication epoch 0, matching the Auth ceremony.
- Turnstile, telephone delivery and the authenticator used local test fixtures.
  The Governance proof API, Auth handoff and Visa root issuance were not stubbed.
  Existing browser test configuration was unchanged. Other registration methods
  were not exercised by this run.
- Ruby, Node and Bash syntax checks and `git diff --check` passed.
