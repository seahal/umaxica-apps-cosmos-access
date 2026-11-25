# Base App and Org browser verification

The final Org browser run exercised Access `b337af7bb` and Governance `7b1ded8f0` in their
development worktrees, with Ruby 4.0.9 and temporary Bundle manifests. The browser loaded the
development hosts over HTTPS through the tunnel. Access used a development process environment
override containing the Governance public key under its Org-specific key identifier. Registry reload
and the global key identifier uniqueness check passed.

| Flow                       | Observed browser and server results                                                                                                                                                                                                                                             |
| -------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| App passkey sign in        | Passkey verification 303, Auth handoff 303, Visa result 303, Base callback 303 to `/dashboard`, authenticated dashboard 200 and session cookie present.                                                                                                                         |
| App email sign up          | Turnstile accepted, OTP submit 303 with local file delivery, OTP verification 303 to birthdate, birthdate submit 303, Governance H1 and Auth signed completion 303, browser returned to `/sign/in`. Account creation completes before a separate sign-in.                       |
| Org normal passkey sign in | PAR 201, existing authorize path 303 twice, Auth admission and sign-in page 200, passkey verification 303, Auth handoff 303, Visa result 303, token exchange 200, Base callback 303, dashboard 302 through selector 303 to authenticated dashboard 200. Session cookie present. |

The passkey runs used Chromium via Playwright and the WebAuthn virtual authenticator. Access held
the signing key and verified browser registration evidence. Governance stored only the public
credential and its signed record. Org used two distinct development passkeys for the same Operator,
as required by the existing Org policy. Rails runners applied the additive migrations and restored
reference data in the loopback development databases. The App email run was operated by the owner in
a normal browser. The development registration flag was disabled after that run.

The final Org verification ran `bash /tmp/cosmos-org-browser.2iI0nP/run.sh`, which runs a temporary
Node Playwright driver and uses the existing Rails runners for disposable credentials. Targeted
verification included the following commands with the temporary Bundle manifests and
`PARALLEL_WORKERS=1`:

- Access
  `bin/rails test test/controllers/visa/oauth_token_rate_limit_test.rb test/controllers/visa/oauth_pushed_authorization_requests_controller_test.rb`
  passed 18 tests and 250 assertions.
- Governance `bin/rails test test/resolvers/base_zenith_identity_resolver_test.rb` passed 8 tests
  and 14 assertions.
- Governance `bin/rails test test/adapters/base_fapi_visa_client_test.rb` passed 3 tests and 37
  assertions.

These runs cover the three flows above in development. Other sign-up and sign-in methods are outside
this evidence.
