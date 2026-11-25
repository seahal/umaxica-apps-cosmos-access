# Base App Google registration and sign-in in the owner’s browser

On 2026-11-20 JST, the owner tested with a Google account in the development environment. The log
review used the Access worktree at `4b27b39e9` and the Governance worktree at `d9a0f301f`.

| Stage                   | Observed result                                                                                                                                                                                                        |
| ----------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Registration callback   | Google returned to Auth and the callback returned 303. The confirmation screen rendered with 200 after the translation fix in `4b27b39e9`.                                                                             |
| Registration completion | Confirmation and birthdate submissions returned 303. Governance processed the signed registration handoff and Auth continued through Visa. Base callback returned 303 and the authenticated dashboard returned 200.    |
| Separate Google sign-in | The owner reused the same Google account in a separate sign-in attempt. The Google callback returned 303, Governance’s authentication proof endpoint returned 200, and Auth handoff and Visa result each returned 303. |
| Base session            | Visa token exchange returned 400 on the first request and 200 on the retry. Base callback returned 303, the dashboard identity endpoint returned 200, and the authenticated dashboard returned 200.                    |

Verification used the Access and Governance development HTTP logs and the owner’s reports of
completing both browser flows.
