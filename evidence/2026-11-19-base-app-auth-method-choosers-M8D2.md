# Base App authentication method screens

The Auth App uses the pre-split method chooser layout and translations from Access `308af3589`.
Chromium opened the sign-in chooser from Base, followed the sign-up link, and verified the four
registration controls and that both contact entry pages rendered. No mail, SMS, or provider requests
were sent.

| Screen  | Methods verified                             |
| ------- | -------------------------------------------- |
| Sign in | Passkey, email, Secret phrase, Google, Apple |
| Sign up | Email, telephone, Google, Apple              |

Google and Apple use the original form actions and brand artwork. Social backends remain
unavailable. Contact registration displays its first screen and currently prevents submission until
the approved OTP and registration handoffs are connected. The other sign-in choices are UI entries
only. The restored screens keep the existing App URLs. The Org UI was outside this change.

Access route and passkey controller tests passed with 38 runs and 387 assertions.
