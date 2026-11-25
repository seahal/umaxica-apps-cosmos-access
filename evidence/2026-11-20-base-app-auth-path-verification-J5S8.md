# Base App authentication path verification

The checks below ran on the Access worktree at `886554adb` and the Governance worktree at
`c5b142c1a`. Both worktrees contained in-progress changes, including the Secret path. The results
describe the development environment and worktrees used for verification.

| Base App path            | Evidence                                                                                                                                                     | Remaining verification                                                                                                                                                            |
| ------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Email sign up            | Access and Governance tests cover OTP, birthdate, and account registration.                                                                                  | Repeat browser registration through account creation on the current worktree with the configured delivery path.                                                                   |
| Telephone sign up        | Six tests cover the SMS confirmation, birthdate, user-verified passkey, and cancellation boundaries. Development uses the test SMS adapter.                  | Complete SMS confirmation, passkey enrollment, and account creation in a browser. Confirm return to sign in and separately verify that the enrolled passkey opens a Base session. |
| Google and Apple sign up | Both browser POSTs returned 303 to the respective provider, with S256 and nonce.                                                                             | Finish provider consent, callback, and account creation in a browser.                                                                                                             |
| Google and Apple sign in | Both browser POSTs returned 303 to the respective provider, with S256 and nonce. Access tested verified subject handoff after both provider callbacks.       | Finish real provider callback and confirm a Base session.                                                                                                                         |
| Email sign in            | OTP tests cover successful handoff, one-time use, cancellation, and uniform public response to queue failure.                                                | Receive and enter an email OTP in a browser and confirm a Base session.                                                                                                           |
| Passkey sign in          | Existing browser evidence records completion. Twelve current tests check challenge availability and assertion handling.                                      | Repeat the full browser path against the current worktrees.                                                                                                                       |
| Secret sign in           | An admitted browser displayed the form. Two submitted requests returned 422. The running Governance process was missing `APP_SECRET_SIGN_IN_REISSUE_CUTOFF`. | Configure the development cutoff and use a confirmed development-only Secret issued after it. Verify the browser callback and session.                                            |
| Sign out                 | Existing browser evidence records completion. Sixty-one Access tests cover current-device logout, realm isolation, and queue failure.                        | Repeat the browser path against the current worktrees.                                                                                                                            |

Browser entry checks used Chromium and observed the outbound redirect for social methods. Provider
authentication and consent were outside the recorded entry checks. Rails tests used the test
databases with `PARALLEL_WORKERS=1`.

## Passkey and logout browser retest

Chromium with a disposable WebAuthn virtual authenticator exercised the public development entry on
Access `7f370aa67` and Governance `c5b142c1a`. The first run, with App sign-in disabled, returned
503 at the passkey options request. With App sign-in temporarily enabled, the browser obtained a
Base RP session and reached the landing page without interruption. The Visa logout confirmation
returned 303 and Base logout completion returned 200. The Base RP session cookie was absent after
logout, and a fresh dashboard request redirected to the sign-in entry. The development sign-in flag
was restored after the run.
