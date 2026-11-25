# Base App sign-in with a passkey enrolled during email registration

Baseline: Access `ca2f99e8e`, Governance `9d1978e04`.

The Access authenticator test now creates a real WebAuthn credential and uses the H3 signer to
produce its PS256 record. The lookup fixture returns that record in the Governance response.
Before the fix, the WebAuthn assertion was refused because the authenticator decoded the public
key that the WebAuthn library expects to receive in encoded form. The authenticator now passes the
same key representation that enrollment produced.

The commit includes the existing worktree change that implements the verifier's backup eligibility
keyword. The committed authenticator already used that keyword. The stored counter still applies
to single-device credentials, and Governance retains authority for the counter update.

Command: `bin/rails test test/services/client_auth_passkey_authenticator_test.rb test/adapters/client_auth_credential_record_verifier_test.rb test/controllers/auth/app/base_fapi_passkeys_controller_test.rb test/controllers/auth/app/base_app_email_registration_passkeys_controller_test.rb test/services/webauthn/verifier_uv_policy_test.rb`.
Result: 22 tests, 102 assertions, no failures, errors or skips.

This verifies the signature and assertion in Access and the expected Governance lookup and commit
calls. Live browser sign-up and subsequent sign-in remain pending on working SES credentials.
