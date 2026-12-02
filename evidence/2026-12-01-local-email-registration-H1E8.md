# Local Email registration browser attempt

- Access HEAD: `74fb23889174d30fb4ee2c61249a5975f142b777`.
- Cockpit HEAD: `987bf8f96c19e28f57c9b928bad0dc4e503b77a0`.
- Used both working trees, including the registration and authentication epoch
  changes and the dedicated Email browser scenario.
- `bash scripts/registration-e2e/run.sh ../umaxica-apps-cosmos-cockpit email`
  entered Email Sign Up and verified the OTP in one Chromium context.
  Email start and OTP verification returned 303, the birthdate form returned
  200, and the birthdate submission returned 503.
- The birthdate action issues encrypted H1 before redirecting to Jump. The
  configured H1 key loader requires Rails development, whereas the dedicated
  runner requires Rails test and checks that it uses test databases. The
  three-origin proxy does not route Jump. No real Governance H2 response, Auth
  OIDC handoff or Visa issuance was observed for Email.
- The existing browser restrictions, application key guards and dedicated
  proxy allowlist were unchanged.
