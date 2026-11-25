# App session-limit recovery verification

## Reproduction

At Access `d888e91da0c9ed941516a2340c999c8c804b1261` and Governance
`6334a626f77e1a92e603d346334425748a105eeb`, the development account had three active App Visa roots.
A browser reached session selection and left a pending choice. Later verified sign-ins reached the
Visa result endpoint, then received `access_denied` at Base with no token exchange. The failure also
occurred in a private window. See the
[earlier browser observations](2026-11-21-app-existing-visa-session-sign-in-5E8B.md).

## Replacement

With the replacement patch applied, database-backed tests verified that a fresh authorization
replaces the pending choice, the old authorization is canceled, and a stale selection cannot end a
root or issue a code. They also verified expiry and the one-below and two-selection capacity
boundaries. Both repositories had unrelated local edits. An exported Access test tree included the
committed baseline plus this patch and used the host's installed test runtime.

The public development browser retry stopped before the PAR controller. Access was returning a
pending-migration error for uncommitted step-up work. The complete browser flow at phone, tablet,
and desktop widths and an independent-connection concurrency trial remain open.

## Verification by item

| Item                        | Tested revision and result                                                                                                                                                                                                                                                                                        |
| --------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Replace abandoned selection | Access `a909dd4e65d75cf904ef13d10da1f0de26acc421`. Four focused tests and 50 assertions passed. The broader run had 37 tests, 426 assertions and two failures. The same two failures reproduced on the original revision. They concern a cache-control assertion and a checkbox expectation for single selection. |
| Refusal logging             | Access `ec1b3caa7cdbc142389ca1e1facf42f628320bfe`. Five focused tests and 34 assertions passed. Tests verified that a refusal emits exactly one event with realm, a stable reason and a digest.                                                                                                                   |
| Visa recovery text          | Access `e36f677b64ab5e90da95bc88cce85efcdf54abfa`. Seven request tests and 117 assertions passed. Chromium rendered a Rails-generated test selection at 390, 768 and 1440 pixels and replaced the form with guidance after a synthetic history restoration returned 410.                                          |
| Base recovery action        | Governance `c734c7adb6d8b6f1430a87ca301d13f0fbac43e2`. Fourteen tests and 178 assertions passed. In live development Chromium at 390, 768 and 1440 pixels, the interruption returned HTTP 200 with no-store, and its retry link opened Base `/sign`. The error callback itself was verified in the request test.  |
| Development root hygiene    | Two existing Access tests and 33 assertions passed for realm-specific confirmed logout and grant-only revocation. See the [backlog finding](../docs/backlog/2026-11-21-development-app-visa-root-hygiene.md).                                                                                                     |

Scoped RuboCop passed for the changed Ruby files. ERB lint and the commit hook passed for the
altered Visa templates. The test commands used `bin/rails test` on the App authorization result
finalizer, Visa resolution and Auth history controllers, the Base browser entry and login exchange
operation, and the focused logout and token-revocation cases.

The lifecycle writer invariant caught the first placement of the replacement transition in the App
model. After moving the write into the existing authorization transition concern, both the focused
run (6 tests and 54 assertions) and the full lifecycle and CSRF guard run (7 tests and 14
assertions) passed. The correction did not change the stored states.

## Live App passkey session selection after the development DB update

On 2026-11-21 JST, Access was at `6b46e45d5e121936cb332c94bcc389727e3a71cd` and Governance at
`c734c7adb6d8b6f1430a87ca301d13f0fbac43e2`. Both development worktrees had unrelated local changes.
The App and Org development Access databases had all four pending Step-Up migrations applied, and
the Base App public entry reached the Auth sign-in page.

- At 08:12–08:13, live passkey verification and the Visa result GET returned 303, then the Visa
  selection GET returned 200. Submitting one choice returned 303. The Visa token endpoint returned
  400 and then 200. Base's callback returned 303 and the protected dashboard returned 200.
- A read-only Access DB check found a resolved selection, exactly one authority-stop record for that
  selection, and a redeemed authorization grant. This browser run confirmed ordinary resolution at
  capacity and Base session establishment.
- No abandoned-selection replacement was observed in this window. With the later user-initiated
  logout completed, two active Visa roots remained. The next fresh sign-in can fill the third slot;
  the stale-tab refusal still requires a separate live attempt.

## Live setup for the replacement trial

At 08:22–08:23 JST, a fresh App passkey sign-in returned 201 at PAR, 303 at passkey verification,
200 at the Visa token endpoint after its initial 400, 303 at the Base callback, and 200 at the
protected dashboard. The Access writer showed three active roots for the same test account. Access
was at `4ffb352bd23527c8ff81b26ffb51a95a8ef2b231` and Governance was at
`c734c7adb6d8b6f1430a87ca301d13f0fbac43e2`. The development worktrees had unrelated local edits.

The replacement trial was paused to investigate a logout refusal. After the third root was
established, no new passkey authorization or resolution GET was observed. The stale-page refusal and
completion of a replacement selection therefore remain unverified in this trial.

## Replacement and callback regression

Access revision `009ecb6a910735225f4d0bc45d7b71677e4d9ad9`. The replacement test ran before commit
with the same assertions. The commit hook added two blank lines. Both repositories had unrelated
local changes, so these results describe the working trees as tested.

- Access ran
  `direnv exec . bin/rails test test/services/visa/app/oidc_authorization_result_finalizer_test.rb test/controllers/visa/app/sign/in/resolutions_controller_test.rb`.
  All 38 tests and 474 assertions passed. In the same scenario, the old pending selection returned
  410, the old authorization issued no code, and submitting the new selection revoked exactly the
  selected root. Visa sent a 303 to Base's callback with the replacement authorization's state and
  code.
- Governance revision `bbd6a43936df8b1ce24154a423e05fbe6e5961ee` ran
  `direnv exec . bin/rails test test/integration/base_fapi_browser_entry_test.rb test/operations/base_fapi_login_finalizer_test.rb test/operations/base_fapi_login_exchange_operation_test.rb`.
  All 19 tests and 265 assertions passed. With the token HTTP boundary stubbed, the callback tests
  exercised signed ID-token validation and RP session creation in both realms, as well as refusal
  paths for expired and repeated attempts.

The live two-browser replacement trial still needs the original selection to be abandoned, the stale
screen to be refused, and the replacement to reach the Base dashboard. No result from that trial was
observed.

## App resolution regression follow-up

Access `369db1182c821ea297ac9c523419ac7041b4ddb6` ran the following against the
local test databases. The worktree contained other changes, including edits
to the finalizer tests.

```sh
direnv exec . bin/rails test \
  test/concurrency/oidc_session_resolution_lock_test.rb \
  test/services/visa/app/oidc_authorization_result_finalizer_test.rb \
  test/controllers/visa/app/sign/in/resolutions_controller_test.rb
```

All 39 tests and 478 assertions passed. The concurrency case verified that the
same subject's resolution waits on the writer transaction across connections.
The [two-profile browser check](../docs/backlog/2026-11-21-app-session-resolution-browser-recheck.md)
remains open.

## Current concurrency and development log check

Access `929ca1ed9` passed 39 tests and 478 assertions across the App
authorization result finalizer, resolution controller, and independent
connection lock test on the existing test databases. The worktree
contained unrelated edits. The lock test verifies that a resolution for
the same subject waits on the writer transaction across connections.

The development access log contains successful resolution GET and POST
responses. Its rows do not have timestamps or a correlation identifier
for the pair of browser attempts. These responses cannot establish
that the stale selection was refused before a replacement reached Base.
The live two-browser acceptance item remains open.
