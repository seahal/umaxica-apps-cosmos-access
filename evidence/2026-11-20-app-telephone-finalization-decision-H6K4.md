# App telephone finalization decision and regression check

On 2026-11-20 the owner approved the existing signed Governance API as the App telephone
registration completion path. The verified passkey remains required. After the verified completion
response, the browser returns to ordinary sign-in. See the
[accepted finalization ADR](../adr/sign-up-finalization-in-auth.md#app-telephone-registration-completion-owner-approved-2026-11-20).

The local Rails suite covered the telephone registration, birthdate and passkey controllers, SMS
payload validation and OTP receipts. It passed seven tests and 76 assertions. No new live SMS
delivery or full browser sign-in was performed.
