# Restore stealth Turnstile before APP passkey sign-in challenge issuance

Status: Implemented on 2026-11-25. The options endpoint verifies a stealth token before identifier
resolution and challenge issuance; see
[Turnstile stealth placement](../security/turnstile.md#stealth-placement). Replay and wrong-ceremony
refusal are enforced by `JitSecurityTurnstileVerifier#verify_for_ceremony`; the controller tests
cover missing, blank, rejected and valid tokens. Not yet checked in a real browser against
Cloudflare.

At f84c87b06 the APP sign-in page submitted a stealth Turnstile token with the WebAuthn options
request, and the server verified it before issuing the challenge. The options endpoint restored in
e4eb921e5 omitted this check. The current
[page](../../app/views/auth/app/sign/in/passkeys/new.html.erb) and
[options controller](../../app/controllers/auth/app/sign/in/passkey/options_controller.rb) retain
the gap. The [placement ADR](../../adr/turnstile-visible-placement-policy.md) specifies stealth mode
for this flow.

## Acceptance

- The ordinary APP passkey sign-in page obtains a fresh stealth token and submits it with the
  options POST. The server validates it for the intended action, hostname and admitted ceremony
  before marking the method started or issuing a WebAuthn challenge.
- Exercise the public options endpoint with a valid, missing, blank, rejected, replayed and
  wrong-ceremony token. Only a valid token in an eligible ceremony advances the normal flow. Refused
  requests leave the method state unchanged and issue no challenge. Verify that an admitted browser
  can retry with a fresh token.
- Verify the browser completes the existing assertion step after one successful Turnstile check.
  Preserve admission, CSRF, throttling and WebAuthn verification. Carry this placement forward when
  implementing
  [identifier-first APP sign-in](2026-11-23-app-identifier-first-passkey-and-secret.md).
