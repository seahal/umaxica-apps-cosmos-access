# Operate Auth and Visa availability flags

This playbook covers Access. Use the Access Flipper UI at `flipper-access.umaxica.dev`, or the Rails
console for the intended Access environment. `bin/rails feature_flags:status` reads the registered
flags and their current values. `bin/rails feature_flags:register` creates missing entries without
enabling them. For the switches below, ON permits the listed operation and OFF or unset closes the
checks that read the switch. The normal flag store is Access's `primary` PostgreSQL database. See
the [open coverage items](../backlog/2026-11-20-auth-visa-flipper-coverage.md).

## Choose the switch

| Switch                                                                        | What OFF can do today                                                                                                                        | Limits                                                                                                                                                                                 |
| ----------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `sign_up_available_app`                                                       | Hide App's four registration choices and refuse new email, telephone, Google, and Apple registration starts.                                 | No individual email or telephone registration switch. Some started procedures can continue.                                                                                            |
| `sign_in_available_app`                                                       | Hide App's five sign-in choices, refuse new starts at the method entry points, and refuse new App passkey challenges.                        | An already issued passkey challenge or in-progress OTP or social callback can reach later steps.                                                                                       |
| `social_ceremony_app_google`, `social_ceremony_app_apple`                     | Hide the selected provider and refuse its new starts. The other provider has its own switch.                                                 | Each provider switch covers both registration and sign-in. Existing OAuth callbacks do not recheck the switch at middleware entry.                                                     |
| `sign_in_available_org`, `sign_up_available_org`, `social_ceremony_org_entra` | Registered Org switches.                                                                                                                     | Current Org normal passkey challenge issuance does not enforce the Org sign-in switch. These switches do not make unavailable Org methods usable.                                      |
| `fqdn_available_auth_service`, `fqdn_available_auth_staff`                    | Return HTTP 503 at the Rails origin for the selected Auth host, including OAuth and health endpoints.                                        | Cloudflare can answer requests independently of Rails.                                                                                                         |
| `fqdn_available_visa_service`, `fqdn_available_visa_staff`                    | Return HTTP 503 at the Rails origin for the selected Visa host, including machine and health endpoints.                                      | Stopping Visa can affect Base session rechecks and logout.                                                                                                     |

## Change and verify

1. Record the environment and the current settings of the switches you will touch. Use a separate
   test account and an isolated environment for a rehearsal. In the Flipper UI, open the exact flag
   and change its global availability. From the Rails console the equivalent App sign-up change is
   `Flipper.disable(:sign_up_available_app)`. Verify the flag with
   `FeatureFlags.enabled?(:sign_up_available_app)` or `bin/rails feature_flags:status`.
2. For an App flow switch, start from Base with a fresh browser session. Check the affected options,
   then test the direct start endpoint with a valid admission. A bare `/sign/in` request can fail
   its admission check independently of the flag. Check the other flow and provider as applicable.
   Test an already-open attempt separately if the change needs to stop ongoing work.
3. For a host switch, verify an application endpoint and an origin health endpoint both return
   `503` on the stopped host. Check equivalent requests on the opposite realm. Check public URLs
   separately because Cloudflare can respond before a request reaches Rails.
4. Restore the prior flag settings in the same environment. For a flag that was globally ON, use the
   UI or the matching `Flipper.enable(...)` call. Recheck the affected starts and normal health.
   Record status codes and flag states without codes, tokens, authorization references, or contact
   details.

Flipper changes do not undo completed processing, delete accounts, or revoke established sessions.
For revocation during database recovery, use the
[Base session recovery playbook](base-session-recovery.md).
