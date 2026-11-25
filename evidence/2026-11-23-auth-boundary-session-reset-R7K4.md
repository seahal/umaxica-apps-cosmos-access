# Auth and Visa authentication boundary session reset audit

Date: 2026-11-23
HEAD: `72009faeee9c67eb0c73d704cbfe77223377d6f9`
Uncommitted changes affected results: yes. The worktree already contained extensive staged,
unstaged and untracked changes. They were preserved; no staging changes were made for this task.

## Boundary audit

| Boundary | Status | Evidence and disposition |
| --- | --- | --- |
| Visa App and Org sign-in root issuance | Fixed | `app/controllers/concerns/base_fapi_authorization_result.rb:61-69` builds the RP callback URL, resets the Visa session, then issues root cookies. App delegates only a completed result to this method (`app/controllers/visa/app/oidc/results_controller.rb:18-26`); Org uses the shared path (`app/controllers/visa/org/oidc/results_controller.rb:18-20`). |
| Visa App PendingResolution result | Compliant by design | `app/controllers/visa/app/oidc/results_controller.rb:18-26` returns to resolution before the shared reset point. The resolution screen and later commit still need the admission nonce. |
| Visa App resolution commit | Fixed | `app/controllers/visa/app/sign/in/resolutions_controller.rb:40-52` validates selections and commits finalization before delegating committed issuance to the reset point above. `test/controllers/visa/app/sign/in/resolutions_controller_test.rb:168-204` asserts nonce and pre-sign-in state are removed after commit. |
| Visa App resolution cancellation | N/A for session reset | `app/controllers/visa/app/sign/in/resolutions_controller.rb:62-70` cancels that transaction and redirects without resetting the shared browser session. There is one session `auth_admission_browser_nonce` (`app/controllers/concerns/base_admission_browser_binding.rb:14-25`), consumed by PAR navigation (`app/controllers/concerns/base_pushed_authorization_navigation.rb:15-25`). Clearing it for one cancelled transaction could invalidate another pending PAR in the same browser. |
| Visa App FAPI cancellation | N/A for session reset | `app/controllers/visa/app/oidc/cancellations_controller.rb:12-34` validates the transaction binding and cancellation handoff before redirecting. It retains the same nonce for other pending PARs, for the reason above. |
| Auth App and Org sign-in handoff | Fixed | `app/controllers/auth/app/sign/oidc_handoffs_controller.rb:48-56` completes the Auth ceremony, builds the Visa result URL, deletes `auth_sid`, and resets the Auth session before redirecting. Org inherits this implementation (`app/controllers/auth/org/sign/oidc_handoffs_controller.rb:7-23`). Email OTP, App/Org passkey, Secret and social sign-in converge on this handoff (`app/controllers/auth/app/base_app_email_sign_ins_controller.rb:95-100`; `app/controllers/auth/app/sign/in/passkey/verifications_controller.rb:51-62`; `app/controllers/auth/app/sign/in/secrets_controller.rb:65-69`; `app/controllers/auth/app/base_app_google_callbacks_controller.rb:17-26,115-121`). Google and Apple callbacks use that same controller (`config/routes/auth.rb:156-165`). Google registration completion also hands off directly (`app/controllers/auth/app/base_app_google_registration_answers_controller.rb:13-19`); Apple registration uses the shared answer controller with the Apple method (`app/controllers/auth/app/base_app_apple_registration_answers_controller.rb:6-11`). |
| Auth sign-entry cancellation | Compliant | Committed cancellation deletes `auth_sid` and resets the Auth session before redirecting to Visa (`app/controllers/auth/app/sign/cancellations_controller.rb:20-33`). |
| Auth email and telephone registration-to-sign-in | Compliant by design | Email answer completion retains only the admission and explicit registration-to-sign-in references, then deletes its registration state (`app/controllers/auth/app/base_app_email_registration_answers_controller.rb:38-47`). Telephone passkey registration does the same (`app/controllers/auth/app/base_app_telephone_registration_passkeys_controller.rb:62-69`). The subsequent handoff removes these references. |
| Visa refresh failure, inactive root/device, and risk refusal (App and Org) | Fixed | The three branches in `app/controllers/concerns/op_browser_session_request.rb:136-167` clear OP cookies and reset the Visa session. Both realms use this concern. Reset remains outside `clear_auth_cookies!` (`app/controllers/concerns/op_browser_session_request.rb:57-63`), which is also used by committed logout. Risk refusal commits the root stop before cookie/session cleanup (`:160-166`). |
| Auth step-up completion and committed cancellation (App and Org) | Fixed | `app/controllers/concerns/base_step_up_passkey.rb:51-71` constructs the target, deletes `auth_sid`, and resets the Auth session after completion or cancellation commits. Existing tests assert Auth session cleanup for email OTP/TOTP and passkey completion/cancellation (`test/controllers/auth/step_up_codes_test.rb:57-75,102-113`; `test/controllers/visa/oauth_pushed_authorization_requests_controller_test.rb:1207-1225,1311-1343,1453-1477`). |
| Visa step-up completion (App and Org) | Compliant by design | `app/controllers/concerns/base_step_up_completion.rb:22-30` removes only the admission nonce after constructing the completion target. It preserves OP root cookies and unrelated Visa session state. App/Org flow assertions are in `test/controllers/visa/oauth_pushed_authorization_requests_controller_test.rb:375-381,490-496`. |
| Committed Visa OIDC logout | Compliant | `app/controllers/concerns/sign_oidc_logout.rb:278-282` clears OP cookies, clears `Actor`, resets the Visa session, then writes the completion marker. |
| No-hint, no-OP-session cross-site logout GET | Compliant and regression-covered | `app/controllers/concerns/sign_oidc_logout.rb:285-295` leaves cookies and session untouched. App and Org integration cases assert the pending logout request remains and no cookies, completion marker, or root stop are written (`test/integration/oidc_current_device_logout_test.rb:2025-2095`). |
| Cookie and session boundary attributes | Compliant in current source | OP cookie names use the host prefix when secure mode requires it (`app/controllers/concerns/authentication_cookie_name.rb:7-30`); Rails session options set host-only scope, secure mode, HttpOnly and SameSite (`lib/jit_session_cookie_config.rb:23-41`). OP cookies use strict SameSite and root path (`app/controllers/concerns/authentication_cookie_service.rb:28-45`). |
| Legacy `BaseFapiAuthorizationResponse` concern | N/A; no live callers | `app/controllers/concerns/base_fapi_authorization_response.rb:6` defines the concern, but source search found no application, test, library or configuration references to it. It remains untouched. |
| Browser history / Inertia | Current source check passed; broader acceptance remains open | No Inertia or `inertia_clear_history` markers were found in current `app/controllers`, `app/views`, `config/routes.rb`, `package.json` or `Gemfile`. Visa layouts disable Turbo snapshots (`app/views/layouts/visa/app/application.html.erb:10`; `app/views/layouts/visa/org/application.html.erb:10`). The separate removal backlog still tracks broader browser-history acceptance (`docs/backlog/2026-11-19-remove-inertia-rails.md:3-13`); this audit does not claim that browser acceptance was completed. |

The policy update is recorded in `docs/security/session-reset-policy.md:20-40`, and the durable
checklist entry is `docs/checklists/session-management.md:31-36`.

The change leaves existing navigation, binding, validation and response-security ordering in place:
result security headers remain at `app/controllers/concerns/base_fapi_authorization_result.rb:72-74`,
and App cancellation checks document navigation and speculative requests before validating the
binding (`app/controllers/visa/app/oidc/cancellations_controller.rb:12-25`). Session cleanup occurs
only after the relevant result or ceremony has committed and its redirect target has been built.

## Regression coverage added or updated

- `test/controllers/visa/authentication_session_reset_test.rb:18-80` covers App and Org root
  issuance, callback `code`/`state`/`iss`, new access and refresh cookies, and clearing the Visa
  session. Lines 84-120 cover App PendingResolution preserving its nonce and session.
- `test/controllers/visa/app/sign/in/resolutions_controller_test.rb:168-204` covers reset on
  committed resolution.
- `test/controllers/auth/oidc_handoff_session_reset_test.rb:14-103` covers App and Org handoff,
  Auth session and `auth_sid` cleanup, pre-sign-in ceremony keys, and replay refusal.
- `test/controllers/op_browser_session_request_test.rb:534-608` covers invalid and expired refresh
  credentials and risk-stopped roots on both realms, including cookie/session cleanup and root
  revocation.
- `test/controllers/auth/step_up_codes_test.rb:26-75,78-113` covers Auth session cleanup for email
  OTP and TOTP completion. `test/controllers/visa/oauth_pushed_authorization_requests_controller_test.rb`
  adds Visa session/cookie preservation and Auth cleanup assertions for step-up completion and
  cancellation.
- `test/integration/oidc_current_device_logout_test.rb:2025-2095` covers the no-hint cross-site
  logout exception on App and Org.

## Verification

| Check | Result |
| --- | --- |
| Targeted RuboCop on the 12 changed Ruby files | Passed: 12 files inspected, no offenses detected. |
| `git diff --check` for scoped tracked changes | Passed; no whitespace errors reported. |
| `bundle exec brakeman --quiet --no-pager --exit-on-warn --exit-on-error` | Passed with locked Brakeman 8.1.0: 135 controllers, 324 models, 45 templates, 0 errors and 0 security warnings. |
| `bin/brakeman --quiet --no-pager --exit-on-warn --exit-on-error` | Did not reach the scan: the wrapper's `--ensure-latest` lookup failed because the installed Brakeman gem specification had no latest-release date. The direct locked-gem invocation above completed the scan. |
| Requested Rails test files and invariant suites | Not verified; no test assertions ran. The requested set included changed/new tests, existing OIDC result, resolution, handoff, refresh, logout, cancellation and step-up tests, plus `test/security/invariants/auth_visa_session_isolation_invariant_test.rb` and `test/security/invariants/csrf_verification_strategy_invariant_test.rb`. Plain `bin/rails test ...` stopped during boot because `PUBLIC_AUTH_SERVICE_URL` was missing. `direnv exec . bin/rails test ...` loaded the configured environment but stopped before tests because the sandbox host PostgreSQL socket at `$PWD/tmp/sock/pg` did not respond. The development container's PostgreSQL socket was healthy when checked internally. |
| `direnv allow .` to restore the workspace environment for tests | Blocked by automatic approval review. The reviewer stated this would persist trust for the modified workspace `.envrc` and load `.envrc.credential`/`.envrc.local`, which could expose secrets without direct approval. No trust bypass, credential edit or alternative environment loading was attempted. |

Required Rails behavior and invariant suites remain pending an approved environment. No secrets,
credential contents, raw cookies or token values are recorded here.
