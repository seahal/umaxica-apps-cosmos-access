# Access Auth and Visa per-path Flipper controls

Proposal · 2026-11-20

Keep the four existing Auth and Visa hostname switches. Inside an enabled host, give each
working sign-in, sign-up, and sign-out path one independent Flipper flag. Replace the broad
`sign_in_available_*` and `sign_up_available_*` checks in these paths. Replace the shared App
Google and Apple checks with separate login and registration flags. The table proposes twelve
flags for the currently working paths.

## Available paths and proposed control points

Auth paths below are on the relevant App or Org Auth host. Sign-out starts in Base and reaches
the corresponding Visa host. Browser evidence is from development.

| Surface | Operation | Proposed Flipper flag | Effective entry and enforcement point | Existing evidence |
| --- | --- | --- | --- | --- |
| App | Passkey sign-in | `sign_in_available_app_passkey` | `POST /sign/in/passkey/options`, before issuing a WebAuthn challenge. Read the same flag before accepting the assertion on `POST /sign/in/passkey/verification`. | [App and Org passkey sign-in](../evidence/2026-11-19-base-app-org-browser-verification-R8Q6.md) |
| App | Email OTP sign-in | `sign_in_available_app_email_otp` | `POST /sign/in/email`, before OTP issuance or resend. Read the same flag at OTP verification before authentication. | [Email OTP browser run](../evidence/2026-11-20-base-app-email-otp-browser-V6N4.md) |
| App | Secret sign-in | `sign_in_available_app_secret` | `POST /sign/in/secret`, before submitting the Secret proof to Governance. | [Secret browser run](../evidence/2026-11-20-base-app-secret-sign-in-browser-S8R4.md) |
| App | Google sign-in | `sign_in_available_app_google` | `POST /social/google/session`, in the OmniAuth request phase before creating provider state or redirecting. Use the same flag at the callback, based on the admitted login intent. | [Google browser run](../evidence/2026-11-20-base-app-google-registration-login-P4N8.md) |
| App | Apple sign-in | `sign_in_available_app_apple` | `POST /social/apple/session`, at the same OmniAuth boundary as Google, with Apple and the admitted login intent. | [Apple browser run](../evidence/2026-11-20-base-app-apple-registration-login-A6K3.md) |
| App | Email sign-up | `sign_up_available_app_email` | `POST /sign/up/email`, before first OTP issuance. Apply the same flag on the OTP resend and verification paths and before dispatching the final registration request to Governance. | [Email registration browser run](../evidence/2026-11-20-base-app-email-otp-browser-V6N4.md) |
| App | Telephone sign-up | `sign_up_available_app_telephone` | `POST /sign/up/telephone`, before first SMS OTP issuance. Apply the same flag before OTP resend or verification, enrollment challenge issuance and the final registration request. | [Telephone registration browser run](../evidence/2026-11-20-base-app-telephone-passkey-browser-T6K2.md) |
| App | Google sign-up | `sign_up_available_app_google` | `POST /social/google/registration`, before provider state or redirect. Use the same flag at the callback and final registration dispatch. | [Google browser run](../evidence/2026-11-20-base-app-google-registration-login-P4N8.md) |
| App | Apple sign-up | `sign_up_available_app_apple` | `POST /social/apple/registration`, before provider state or redirect. Use the same flag at the callback and final registration dispatch. | [Apple browser run](../evidence/2026-11-20-base-app-apple-registration-login-A6K3.md) |
| Org | Normal passkey sign-in | `sign_in_available_org_passkey` | `POST /sign/in/passkey/options`, before issuing a challenge. Read the same flag before assertion verification. | [App and Org passkey sign-in](../evidence/2026-11-19-base-app-org-browser-verification-R8Q6.md) |
| App | Browser sign-out | `sign_out_available_app` | Visa App `GET/POST /oidc/logout`. In the shared end-session handler, check before admitting and storing a new interactive logout request. Let an already admitted request confirm, cancel and complete. | [App Chromium logout](../evidence/2026-11-20-base-app-logout-chromium-retest-J9M4.md) |
| Org | Browser sign-out | `sign_out_available_org` | Visa Org `GET/POST /oidc/logout`, at the same end-session boundary with the Org flag. | [Org dashboard logout](../evidence/2026-11-20-base-org-logout-dashboard-return-W7K2.md) |

The Org public sign-up, Entra sign-in, and emergency passkey routes currently point to
`UnavailableCeremonies` in Access. Add flags for those paths when a supported flow is available.
The Org logout evidence includes an intermittent Base completion `404`. A repeat completed with
`200` and subsequent protected navigation redirected to sign-in.
[Auth routes](../config/routes/auth.rb) · [Visa routes](../config/routes/visa.rb)

## App implementation proposal

Use the ten App flags already registered by `db:seed`. Keep an explicit server-side mapping from
operation and method to flag. The chooser and the request handlers read the same mapping through
`FeatureFlags`. The method-specific handler owns the check before its first side effect. Shared
hosts, admission and redirect handlers continue to validate the request and its intent.

| App path | First check | Checks after the flow starts |
| --- | --- | --- |
| Passkey sign-in | Auth Passkey Options, before creating challenge state | Before verifying the assertion and at Visa root-login finalization |
| Email OTP sign-in | Email Sign Ins `create`, before sending the first code | The same `create` check covers resend. Check `update` before confirming the code or calling Governance, and check Visa root-login finalization. |
| Secret sign-in | Secret Sign Ins `create`, before the Governance call that can consume the Secret | At Visa root-login finalization. A Secret already consumed by a successful verification retains its existing one-time semantics. |
| Google sign-in and Apple sign-in | The respective OmniAuth `/session` request phase, before writing provider state or redirecting | Use the provider and the login intent bound to OAuth state at the callback, then the verified method at Visa root-login finalization. |
| Email sign-up | Email Registrations `create`, before issuing the first OTP | Check resend and OTP verification, then check before dispatching the signed registration handoff in the birthdate handler. |
| Telephone sign-up | Telephone Registrations `create`, before issuing the first SMS OTP | Check resend and OTP verification. Check passkey enrollment challenge issuance and verification before the registration commit. |
| Google sign-up and Apple sign-up | The respective OmniAuth `/registration` request phase, before writing provider state or redirecting | Check the callback with the verified signup intent and check before dispatching the signed registration handoff. |
| Browser sign-out | Visa App `GET/POST /oidc/logout`, after validating the OIDC request and before storing a new interactive logout request | Continue a matching pending request and allow its confirmation, cancellation and completion. Keep back-channel logout delivery and noninteractive end-session behavior available. |

The [App Visa result finalizer](../app/services/visa/app/oidc_authorization_result_finalizer.rb#L85)
already has the locked Auth ceremony and validates its method before establishing the root session.
Reuse its stored values `passkey`, `email`, `secret`, `google`, and `apple` to select the sign-in
flag after validating the evidence. Check before the root session and authorization code are
issued. Map a refusal to an availability response through the existing failure boundary. Keep
refresh and silent OIDC authorization on their existing paths.

App email, Google, and Apple registration dispatch a signed handoff that Governance can process
after it leaves Access. The Access cut-off is the dispatch of that handoff. A later OFF in Access
cannot guarantee that a handoff already delivered to Governance will stop. Accept a valid return
for a completed registration and keep any subsequent sign-in governed by its own flag.
[Email registration handoff](../app/controllers/auth/app/base_app_email_registration_passkeys_controller.rb#L40) · [Social registration handoff](../app/controllers/auth/app/base_app_google_registration_steps_controller.rb#L105)

When a method is OFF, hide it from the chooser and have direct starts return `503` without
creating state or making external calls. Keep the chooser and cancellation reachable. If every
method in a chooser is OFF, display the existing unavailable message with the cancel action.
Use the same availability decision at verification and finalization. Return blocked attempts
through existing refusal handling and retain normal expiry and replay semantics.

Remove App's broad sign-in and sign-up gates when the per-method readers go live. Remove the
shared Google and Apple switches from these two App intents in the same rollout, after checking
other readers. Keep the legacy flag values available for a code rollback. Org keeps its current
behavior during this change. Keep the active-user sign-out entry reachable so Visa decides
whether to admit a new logout operation.

Verify from Base with a valid admission. Toggle one App flag at a time and confirm the selected
path is refused, a sibling remains usable, and ON restores the path. For Google and Apple, test
one intent OFF while the other stays ON. Test issued codes, challenges, and callbacks after an
OFF, plus a verified sign-in waiting for Visa finalization. For logout, test OFF before entry
and after the confirmation page has already opened, including cancellation and back-channel
delivery. Resolve the App design and the Sentry ADR change before implementation.

## Org implementation proposal

Use the two Org flags already registered by `db:seed`. Keep the Auth and Visa host switches in
place. Review the controller changes and their shared services before implementing either path.

| Org path | Flipper flag | First check | Checks after the flow starts |
| --- | --- | --- | --- |
| Normal passkey sign-in | `sign_in_available_org_passkey` | On Auth Org `POST /sign/in/passkey/options`, after validating the admission and before issuing the WebAuthn challenge. Use the same flag on the passkey entry screen to show availability. | On `POST /sign/in/passkey/verification`, check after admission and before consuming the challenge or verifying the assertion. At Visa, check again after validating the bound Org passkey evidence and before creating or replacing the root session and issuing an authorization code. |
| Browser sign-out | `sign_out_available_org` | On Visa Org `GET/POST /oidc/logout`, after validating the OIDC request and checking for an existing matching operation, immediately before storing a new interactive logout request. | Allow an admitted request to resume, confirm, cancel and complete. Keep back-channel delivery, session revocation and noninteractive end-session behavior available. |

The Org passkey options and verification controllers inherit the App implementations. Select the
flag from the routed realm and operation inside the shared handler. For normal Org passkey login,
use the Org method flag as the sole per-ceremony availability switch. A blocked Auth request
returns a controlled `503` with `Cache-Control: no-store` and leaves cancellation and expiry
behavior available. Visa Org uses the shared result handler and result finalizer despite the
finalizer's App namespace. Select the Org flag from the validated transaction and passkey evidence.
Preserve the existing OIDC refusal contract to Base and verify that refusal issues no root cookie
or authorization code.
[Passkey options](../app/controllers/auth/org/sign/in/passkey/options_controller.rb) · [Passkey verification](../app/controllers/auth/org/sign/in/passkey/verifications_controller.rb) · [Shared Visa result handler](../app/controllers/concerns/base_fapi_authorization_result.rb#L15)

For logout, place the check in the new-request branch of the shared handler and resolve the flag
from the routed Visa realm. Return a controlled `503` when a new interactive request is blocked.
Leave the Base sign-out entry reachable so Visa can make that decision. Confirmation and
completion retain their existing request and session validation.
[Visa Org logout entry](../app/controllers/visa/org/oidc/logouts_controller.rb) · [Pending logout handling](../app/controllers/concerns/sign_oidc_logout.rb#L94)

### Org review and verification

- Review the inherited Auth handlers, shared Visa result path, and shared logout handler together.
  Check that an Org flag is never selected for App and that the change to the Sign Entry Sentry ADR
  covers its existing Org flow-wide policy.
- From Base Org, test ON, OFF and restored ON using a valid normal passkey admission. Under OFF,
  verify no new challenge is issued. Repeat with an already issued challenge and with verified
  evidence waiting for Visa. Confirm no new Org root session or authorization code is issued.
- For logout, test OFF before admission and OFF after opening confirmation. Check that the second
  case can still cancel or finish, including back-channel delivery and protected navigation after
  completion. Confirm the matching App path stays available while each Org flag is OFF.

## Decision points

- Use the same per-path flag in the method chooser and on the server. When a method is OFF, hide
  or disable that choice and return a controlled `503` with `Cache-Control: no-store` for direct
  requests that would start it. Select the flag from the route, realm and verified server-side
  ceremony context. For OAuth callbacks, use the intent bound to the issued state.
- After a sign-in or sign-up method is stopped, refuse new evidence, provider callbacks and
  finalization for that method. Keep cancellation and existing expiry rules available. Preserve
  completed registration and let the user select any enabled login method. Use one policy per
  method across its mutation boundaries. If binding or finalization cannot resolve the method
  from verified state today, carry that context through the existing Auth-to-Visa handoff before
  removing the broad check. A request already executing can race a flag change.
- Keep both browser sign-out flags ON in normal operation. If one is switched OFF, permit
  already admitted logout confirmation, cancellation and completion, along with back-channel
  delivery and existing session revocation. Keep noninteractive end-session behavior intact.
  The host-wide Visa switch remains capable of stopping the corresponding Visa host.
- Update the [Sign Entry Sentry ADR](../adr/sign-entry-sentry.md) before replacing the broad
  controls. It currently specifies flow-wide admission and finalization checks. Keep the
  existing admission, CSRF, OAuth state, authentication and realm checks at their boundaries.
  Refresh, silent OIDC authorization and step-up keep their existing contracts.

## Rollout and verification

1. Register and explicitly enable the new flags for the currently working paths in the target
   environment before switching the readers. Use the existing fail-closed availability
   convention for an unset method flag. Record the prior values before the rollout.
2. Migrate method readers and remove the broad flow readers in the same rollout. Audit all
   readers of the two shared App provider flags before retiring them. Account linking and other
   provider operations retain their existing availability policy until separately reviewed.
3. From Base, test each path with a valid admission. Verify that OFF stops both UI entry and
   direct requests before OTP dispatch, challenge issuance, provider redirect or new logout
   admission. Check one sibling method, the opposite realm and the other operation for the same
   provider. Re-enable the flag and verify recovery.
4. Start each path before toggling it OFF and check the relevant resend, credential verification,
   callback, finalization or logout completion boundary. Confirm that prior settings are
   restored and that existing sessions and completed registrations keep their intended behavior.
