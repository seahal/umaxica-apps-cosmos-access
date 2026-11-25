# Base App virtual passkey browser check

Access HEAD `1a9cd67e37fff24fd8e5d26e686b95a885d86114`. Governance HEAD
`dbe8827e8a42508abc215b4f4ad0d4ae723a72cc`. The browser exercised the development worktrees,
including the uncommitted Access backchannel configuration and App passkey changes. The second run
included the working-tree correction to read the configured Base origin.

Chromium ran through Playwright (`node <temporary browser driver>`). A WebAuthn virtual
authenticator created a discoverable credential with user verification. Access verified the
attestation with its registration verifier, and Governance verified and stored the signed public
credential in the loopback development database
(`direnv exec . bin/rails runner <temporary seed scripts>`). The browser obtained an assertion and
submitted the ordinary passkey form.

| Stage                                  | Observed                                                      |
| -------------------------------------- | ------------------------------------------------------------- |
| Base sign page and start               | GET 200, POST 303                                             |
| Visa authorization and bootstrap       | 303, 303                                                      |
| Auth admission and sign-in form        | 303, GET 200                                                  |
| Auth passkey form                      | GET 200                                                       |
| Auth passkey verification POST         | 500 initially, 503 after the Base origin lookup was corrected |
| Visa result and token exchange         | Not reached                                                   |
| Base callback and session confirmation | Not reached                                                   |

The first verification POST failed because the Access boot host value has no `base_service` member.
On retry, the configured Base hostname resolved to the edge and timed out on the private Governance
port. A bounded health probe using `curl` returned 200 on the local Governance listener and via the
public HTTPS tunnel. It timed out at the hostname with the development port. The private backchannel
remained unavailable during the browser check.

The following Access test command completed with 24 tests and 92 assertions, with zero failures,
errors, or skips.

```sh
direnv exec . bin/rails test test/unit/webauthn/challenge_store_test.rb \
  test/controllers/auth/app/base_fapi_passkeys_controller_test.rb \
  test/services/client_auth_passkey_authenticator_test.rb
```
