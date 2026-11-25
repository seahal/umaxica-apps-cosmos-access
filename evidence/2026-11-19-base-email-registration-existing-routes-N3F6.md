# Proposal to carry Base App email registration on historical routes

Owner approved on 2026-11-19: reuse this historical URL mapping and carry H3 through the browser
with a short reference. Implementation resumes after a development passkey sign-in is observed
through token exchange and Base session finalization. The baseline is Access `308af3589`.

| Stage                       | Historical route to reuse                                                                           | Proposed behavior                                                                                                                                                                                                                                    |
| --------------------------- | --------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Auth email entry and code   | `GET /sign/up/email/new`, `POST /sign/up/email`, then `GET/POST/PATCH /sign/up/check/email/otp`     | Keep the old entry, OTP display, resend, and verify sequence.                                                                                                                                                                                        |
| Birthdate and H1            | `GET/PATCH /sign/up/check/email/birthdate` on Auth                                                  | After OTP proof and birthdate confirmation, issue the approved encrypted H1 and redirect through Jump to Base.                                                                                                                                       |
| Base receives H1 or H5      | `GET /ceremony_bindings/:binding_ref/confirmation`, helper `base_app_ceremony_binding_confirmation` | Accept the signed, purpose-bound start or cancellation envelope. The signed ceremony reference must match the path binding. Return H2 or H6 through Jump.                                                                                            |
| Auth receives H2, H4, or H6 | `GET /sign/up/guard/email`, helper `auth_app_sign_up_guard_email`                                   | Dispatch according to the browser's Auth registration phase only after verifying the corresponding signed answer. H2 shows passkey enrollment, H4 continues the sign-in, and H6 returns to the chooser.                                              |
| Base receives H3            | `POST /ceremony_bindings/:binding_ref/confirmation`, the same helper                                | Accept only the signed credential record and encrypted envelope through the explicitly initiated cross-origin form. Check origin, browser binding, signed attempt, one-time reference and deadline before the existing account-creation transaction. |
| Auth initiates H5           | `POST /sign/cancellation`, helper `auth_app_sign_cancellation`                                      | For a bound registration, dispatch to registration cancellation. For a plain login, use the current FAPI cancellation. The Auth session phase selects the branch.                                                                                    |

The historical confirmation controller served browser continuity. A restored endpoint needs explicit
isolation between that protocol and registration. Reject mixed parameter sets, unknown purposes,
method mismatches and signed claims that do not match the URL binding. Use only the existing Jump
origin and path policy for GET handoffs. Do not use the RP's OIDC callback for these messages. Its
state, issuer and authorization-code contract stays independent.

The cross-origin H3 form must keep its exact Origin check, one-time binding and size limit. Any
exemption from Rails form-token validation belongs solely to the fully validated H3 branch. The
historical continuation branch retains its own verification. Confirm the restored GET/POST pair runs
in the intended Governance role before using it. Measure the Jump URL with the added path reference
and verify its browser and edge limits again.

This option removes the need for new `/registration/*` and `/sign/up/{answer,cancellation,passkey}`
URLs. It reuses two historical handlers for more than one ceremony, which makes explicit purpose
validation and branch-specific tests prerequisites.
