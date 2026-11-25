# Require Turnstile for the APP sign-in second factor

Status: Proposed. Owner: Access APP sign-in.

Completing the second factor of APP sign-in requires successful server-side Turnstile verification. Either visible or stealth mode is acceptable. Apply this requirement when restoring the currently [unavailable second-factor routes](../../config/routes/auth.rb). The former passkey handler at f84c87b06 checked stealth Turnstile before consuming the WebAuthn challenge.

## Acceptance

- Every enabled APP sign-in second-factor method obtains a fresh Turnstile token for the proof submission. The server validates it for the expected action, hostname and pending sign-in ceremony before consuming the second-factor challenge or accepting the proof.
- Through each public proof endpoint, verify that a missing, blank, rejected, replayed or wrong-ceremony token cannot consume the challenge, complete MFA or establish a session. Verify that a fresh valid token permits a retry while the ceremony remains eligible.
- A valid Turnstile token with invalid second-factor proof still fails. Valid Turnstile and valid proof can complete an eligible ceremony under existing authentication controls.

This item covers the pending second factor during sign-in. The [ordinary passkey sign-in backlog](2026-11-23-app-passkey-sign-in-stealth-turnstile.md) covers challenge issuance for primary authentication. Post-login step-up has a separate lifecycle.
