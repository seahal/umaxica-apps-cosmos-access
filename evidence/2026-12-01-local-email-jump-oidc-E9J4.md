# Local Email registration through Jump and Visa issuance

- Access HEAD: `74fb23889174d30fb4ee2c61249a5975f142b777`.
- Cockpit HEAD: `987bf8f96c19e28f57c9b928bad0dc4e503b77a0`.
- Jump HEAD: `ba58523f7ac80acbeb9cbcfc6a8ed3e9a1f66de5`.
- Used the three working trees and the dedicated `scripts/registration-e2e/`
  launcher. No changes to the existing browser suite or H1 key guards.
- `bash scripts/registration-e2e/run.sh ../umaxica-apps-cosmos-cockpit email ../umaxica-apps-edge-jump`
  ran against verified test databases using the local development H1 recipient
  key pair and real Jump implementation. OTP delivery and Turnstile used
  local fixtures.
- One Chromium context completed Email OTP and birthdate. The browser visited
  real Jump twice, completed the Governance H1/H2 exchange, and went directly
  from Auth accepting H2 to Auth OIDC handoff and Visa result, both HTTP 303.
  There was no Sign In navigation after the birthdate submission. The RP
  callback returned 303 and its dashboard returned 200.
- The signed Governance answer accepted by Auth reported epoch 0. The same
  finalized authorization referenced a completed Auth ceremony and a Visa
  root for the same subject, both with epoch 0. Visa recorded method Email.
- Ruby, Node and Bash syntax checks and `git diff --check` passed.
- Re-ran Email with the key-pair preflight in the final launcher and ran
  Telephone afterward. Both completed with Visa issuance confirmed.
