# Base App FAPI cancellation

The existing Auth and Visa cancellation routes now lead to the registered Base callback. Auth binds
the cancellation to the admitted ceremony and cancels it with the authorization transaction. Visa
checks the registered callback, browser binding and stored cancellation handoff. The response
contains `access_denied`, issuer and state. No token is issued by this route.

Chromium exercised a fresh development login attempt and the explicit cancel button. An initial run
encountered a browser form-action refusal after Auth's 303. The page policy now permits the
configured Visa and Base origins for this user-initiated redirect chain.

| Request                      | Status        |
| ---------------------------- | ------------- |
| Auth POST /sign/cancellation | 303           |
| Visa GET /oidc/cancellation  | 303           |
| Base GET /oidc/callback      | 303           |
| Base GET /sign/interruption  | 302, then 200 |

Records omit all query strings and credential material. This exercise ends in cancellation and does
not verify a successful passkey assertion or Base session.

Access route, passkey and Visa boundary tests passed, 43 runs and 461 assertions.

## Restart after cancellation

Using the same Chromium page and cookie jar, the run returned to the Base interruption page, opened
`/sign` and clicked Continue. The new attempt reached the Auth method chooser. Access development
logs still contain no passkey verification POST or token exchange POST.
