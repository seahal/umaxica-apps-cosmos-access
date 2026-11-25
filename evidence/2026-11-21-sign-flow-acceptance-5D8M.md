# Sign-flow acceptance status

Review of Access `2c2e48b5a5aa4fbbaed33c554716864bb92cf4f7` and Governance
`a2d9ad6e521c98eac0eaa91397e7dfe588689a2a`. Both worktrees contain unrelated changes. This is a
review of recorded outcomes and open gates. It does not include a new test run.

| Gate in the Base FAPI specification                       | Evidence and remaining work                                                                                                                                                                                                                                                         |
| --------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| AC-1 and AC-3, browser continuation and RP session commit | [Ordinary App passkey at capacity](2026-11-21-app-session-resolution-recovery-8N4Q.md) reached the dashboard. Current App and Org entry reached Auth, and callback tests passed on both realms. The replacement scenario still needs a live two-browser test through the dashboard. |
| AC-2 and AC-4, mandatory protocol and refusal cases       | [Registered-client PAR](2026-11-21-registered-client-par-23A6.md) and the session replacement and callback regressions cover selected cases. The independently connected concurrent session-resolution trial and remaining threat-table cases are open.                             |
| AC-5, RP rollout                                          | Base coverage does not establish migration, verification or retirement of every other RP.                                                                                                                                                                                           |
| AC-6, FAPI and scoped OIDC conformance                    | The staging suite has not run. The owner deferred the reference RP. The PS256-only decision records a known OIDC Discovery deviation in the specification.                                                                                                                          |
| AC-7, operational verification                            | [Development TLS](2026-11-21-development-sign-flow-tls-9K2W.md) covers public viewer handshakes. CloudFront origin, cache isolation, key operations and recovery still require deployment evidence.                                                                                 |
| AC-8, design and handoff                                  | The specification contains source references and a review handoff. Runtime readiness depends on the open checks above.                                                                                                                                                              |
| AC-9, step-up                                             | The owner kept this work separate. Verified reactivation in App and Org remains required for overall migration completion.                                                                                                                                                          |

[Whole-repository CI](2026-11-21-sign-flow-ci-audit-7F3Q.md) failed in both worktrees. Targeted
follow-up runs passed, including Access authentication invariants and Governance Discovery retry. A
clean full gate has not been demonstrated.

[Base recovery after Visa refuses logout](../docs/backlog/2026-11-21-base-local-sign-out-after-visa-refusal.md)
remains pending independent security review. Earlier ordinary cancellation and stop tests do not
establish recovery after refusal.
