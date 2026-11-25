# Base App email registration and OTP sign-in in the development browser

Access `ad785294d889e298789bdbf580af2e8b4a31ad61`, Governance
`c1b771c62047458bd28237c59c89b93e59425d2d`. The development working trees included unrelated
changes. The owner operated a fresh browser session. Access used local mail file delivery and the
browser completed genuine Turnstile checks. Governance's registration availability flag was enabled
during registration and restored to OFF before sign-in completed.

| Stage                     | Observed result                                                                   |
| ------------------------- | --------------------------------------------------------------------------------- |
| Base start and Visa PAR   | `303` and `201`, followed by the Auth sign-in chooser                             |
| Email sign-up             | OTP file delivered, verification `303`, birthdate submission `303`                |
| Governance registration   | H1 `303`, a completed email registration persisted, and Auth returned to sign-in  |
| Email OTP sign-in         | New OTP file delivered, entry `303`, code verified with `303`                     |
| Visa handoff and exchange | Auth handoff `303`, Visa result `303`, token exchange `200`, session status `200` |
| Base session              | Callback `303`, dashboard `200`, protected dashboard identity response `200`      |

The mail file appends messages. Initial registration submissions with an unaccepted code returned
`422`. The latest message was confirmed to contain the currently active code; the subsequent
submission continued. This run used file delivery, without testing SES.

The owner then exercised logout. The first navigation after Jump reached Visa with `403`; reloading
the Visa page reached its confirmation screen with `200`. On confirmation the stop and root
revocation committed, the one delivery attempt was acknowledged, and Base's back-channel endpoint
returned `200`. The browser received a Prosopite N+1 exception from the notification polling query.
Browser completion requires a rerun after the correction.
