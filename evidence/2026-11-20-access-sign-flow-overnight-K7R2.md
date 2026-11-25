# Access sign flow and FAPI overnight verification

Date: 2026-11-20 JST. Implementation head: `c454987a3`. Local commits only.

| Step                    | Result                                                                                                                                                                                                                | Verification                                                                                                                                                  |
| ----------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 0                       | Introspection retained at `5875658e3`. No uncommitted introspection paths were found.                                                                                                                                 | Git history and status inspected.                                                                                                                             |
| 1, item 1               | Blocked on the durable FAPI parent for App session resolution. `9e8c07bfd`.                                                                                                                                           | Legacy writers and current FAPI ownership inspected.                                                                                                          |
| 1, item 2               | The existing telephone passkey flow uses the signed Governance API. The requested browser answer lacks a producer. `dd027aa47`.                                                                                       | Registration return and answer verifier inspected.                                                                                                            |
| 1, item 8               | App Visa failure, indeterminate and already-signed-out responses are plain text. `055b5121c`.                                                                                                                         | 62 tests, 824 assertions pass. Chromium at 390, 768 and 1440 px verified the already-signed-out response. Failure variants were checked in Rails integration. |
| 2, A1                   | The issuer-string audience and optional custom payload type were already covered by `5875658e3`.                                                                                                                      | Assertion tests in the focused A8 suite passed.                                                                                                               |
| 2, A8                   | Required DPoP for OAuth refresh and Visa protected endpoints and refused Bearer and unbound tokens. `569b37710`.                                                                                                      | 44 tests, 462 assertions pass.                                                                                                                                |
| 2, A3                   | Kept OAuth refresh credentials stable, removed original DPoP key pinning, bound the next access token to the fresh proof, and retained browser-cookie rotation. `c7d647f8b`.                                          | 68 tests, 488 assertions pass. In both realms, an HTTP refresh succeeds before the root stops and returns `invalid_grant` after the stop.                     |
| 3, items 3–5            | Recorded Toggle and ingress decisions. Inspected requirements: both legacy call sites had no active evaluators; Governance performs account eligibility, withdrawal and App authentication-epoch checks. `c8edfa0b0`. | Read-only trace of the old and current code.                                                                                                                  |
| 3, item 6 and FQDN copy | Removed the unused App web OTP route and clarified the health probe exemption. `c7870d121`, `c454987a3`.                                                                                                              | 16 tests, 147 assertions pass.                                                                                                                                |

Scoped RuboCop passed. Whole-repository RuboCop reported 179 unrelated offenses during Steps 1 and 2
and 178 during Step 3. The broader suites included the existing revocation FQDN format mismatch and
the historical Chronicle audit assertion, plus six Auth ceremony failures reproduced before Step 3.
No ERB files changed. The plain-text screen was the only changed screen. Live cross-repository
sign-in was not exercised during this run.

## Owner decisions and follow-up

- Choose the durable FAPI parent for
  [App session-limit resolution](../docs/backlog/2026-11-20-app-session-limit-resolution.md).
- Confirm whether the
  [existing signed telephone result](../docs/backlog/2026-11-20-app-telephone-registration-answer.md)
  fulfills completion or whether Governance should issue a browser registration answer.
- Agree on the fresh Base admission receiver required for
  [Toggle](../docs/backlog/2026-11-20-app-sign-toggle-admission.md).
- Decide whether to restore sign-in ingress for current non-PAR callers or retire it with A4.
  [Requirements and ingress](../docs/backlog/2026-11-20-app-sign-in-requirements-and-ingress.md).
- After Governance can capture the optional refresh pair, coordinate Base refresh grant enablement
  in Access. The stopped-root tests used existing confidential refresh-capable clients. Base code
  redemption currently omits the refresh token and the refresh exchange refuses Base clients.
