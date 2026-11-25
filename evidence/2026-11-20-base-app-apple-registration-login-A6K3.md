# Base App Apple registration and sign-in in the owner’s browser

On 2026-11-20 JST, the owner tested with an Apple account in the development environment. The log
review used the Access worktree at `7e6caafac` and the Governance worktree at `d9a0f301f`.

| Stage                   | Observed result                                                                                                                                                                                         |
| ----------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Registration callback   | Apple returned to Auth. The callback returned 303 and the confirmation page returned 200.                                                                                                               |
| Registration completion | Confirmation and birthdate submissions returned 303. Governance recorded `registration.completed`. Auth processed the signed response and returned the browser to the sign-in page, which returned 200. |
| Apple sign-in           | The owner reused the same Apple account. The Apple callback returned 303, Governance’s authentication proof endpoint returned 200, and Auth handoff and Visa result each returned 303.                  |
| Base session            | Visa token exchange returned 400 on its first request and 200 on the retry. Base callback returned 303, the dashboard identity endpoint returned 200, and the authenticated dashboard returned 200.     |

Verification used the Access and Governance development HTTP logs, the registration completion
event, and the owner’s browser confirmation.
