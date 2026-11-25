# Base Org sign-in and logout in Chromium

- Access HEAD `a30ff17409b72649d79abc0e53126556cf57f35d`.
- Governance HEAD `c1b771c62047458bd28237c59c89b93e59425d2d`.
- Both development worktrees contained other edits. The Access local environment loaded the existing
  Org keyset plus the approved alias of the Governance public key. The encrypted credentials and
  tracked environment files were untouched. Access was restarted by `bin/dev`. An initial browser
  attempt received an upstream `502` during the restart. Public Visa and Auth liveness returned
  `200` before the successful repeat.

The Chromium browser used two disposable development WebAuthn credentials for an ordinary Operator.
The script used the production browser routes on the development tunnel and kept credential material
out of the recorded output.

| Stage                     | Observed result                                                                                                                                                                                      |
| ------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Sign-in                   | PAR `201`, passkey submission `303`, Visa token exchange `200` after the nonce request, Base callback `303`, dashboard `200`                                                                         |
| Cancel                    | Visa confirmation POST `303`, the original Base session cookie remained, and a fresh dashboard navigation returned `200`                                                                             |
| Cancel destination        | The browser launched from `/sign/out/new` and entered the legacy edit page. On cancel it returned to the fallback `/`, which returned `403`. Return to the original product page remains unverified. |
| Stop                      | Visa confirmation POST `303`, Base back-channel receiver `200`, and Base `/sign/out/completion` `200`                                                                                                |
| Protected page after stop | The old cookie value remained on the completion response. A fresh dashboard navigation redirected to `/sign`, so the cookie no longer conferred Base access.                                         |

The Chromium confirmation pages loaded on the first navigation through Jump. The cross-browser
initial `403` is deferred. Notification-loss timing, a second tab signing in, and a return to the
original product page were outside this browser run.
