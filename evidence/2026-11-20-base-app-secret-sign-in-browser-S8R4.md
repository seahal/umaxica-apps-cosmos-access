# Base App Secret sign-in in the owner’s browser

On 2026-11-20 JST, the owner completed Secret sign-in in the development environment. The log review
used Access f8c8a7368 and Governance d9a0f301f. The cutoff was supplied only to the development
Governance process, and the disposable fixture was issued in the loopback development database.

The initial fixture set a nonstandard discard deadline, which caused a read-only lifecycle error on
consumption. The successful run used the normal credential lifecycle. The owner supplied the
disposable credential and completed Turnstile in the browser.

| Stage                   | Observed result                                                                                                                                |
| ----------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------- |
| Auth                    | Secret form returned 200 and submission returned 303.                                                                                          |
| Governance verification | The signed authentication proof endpoint returned 200. A development DB check confirmed the credential was consumed and unavailable for reuse. |
| Visa exchange           | The token endpoint returned 400 on the first request and 200 on retry.                                                                         |
| Base session            | Callback returned 303. The dashboard identity endpoint and authenticated dashboard returned 200, and the owner confirmed the dashboard.        |
