# App telephone registration answer handoff

Status: Decided (2026-11-30; recorded in `adr/sign-up-finalization-in-auth.md`). Source:
`plans/2026-11-20-app-sign-flow-gap-work-order.md`, item 2.

Telephone registration verifies the passkey, submits the bound registration credential to
Governance over the signed API (`registration_credential`), and verifies its signed completion
result. A browser `/sign/up/guard/telephone` registration-answer callback remains unnecessary.

## Resolution (2026-11-30)

Keep the signed Governance API (`registration_credential`) as the completion transport for App
telephone registration, and extend its `completed` response claims with `authentication_epoch`.
After verifying the completion response, Auth records `method: "passkey"` authentication evidence
and redirects to `auth_app_sign_oidc_handoff_path` through the same shared completion component
used by Sign In and the other three App Sign Up paths.
