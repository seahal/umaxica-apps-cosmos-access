# Auth and Visa browser ceremony deadline

Status: verified

Authority: User authorization on 2026-11-25, based on the task pasted into this chat.

## Purpose

Enforce the immutable, server-issued 30-minute `curfew_at` for one authentication attempt across
Auth and Visa. The attempt is usable only while the owning database clock reads a time strictly
before the deadline. A Sign in / Sign up switch retains the original deadline. An already-open page
may remain visible, but its next request that would display an actionable form, advance the attempt,
or commit it must be refused at or after the deadline.

## Scope

- APP Sign in and Sign up browser flows in Auth, their supporting OmniAuth entry/callback routes,
  and the existing Visa browser screens and submissions for the same attempt.
- APP and ORG Auth Sign in parity for existing admission, passkey, OIDC handoff and history paths.
- Visa APP and ORG consuming continuations that belong to the existing sign-in attempt, and Visa APP
  session resolution.
- The existing `AdmissionCurfewValue`, owning database clock, locked transitions, refusal responses,
  and tests. Auth must commit a new cancellation before the curfew; it may replay an already
  committed cancellation after it, and Visa may finish that cancellation.

## Exclusions

- JavaScript timers, polling, countdowns, or automatic navigation.
- New expiry columns; Base or RP implementation changes; OAuth/OIDC protocol contract changes.
- Established session or token lifetime changes, sign-out changes, ORG registration, or unrelated
  step-up behavior.
- Broad refactoring or changing already-correct paths.

## Endpoint inventory

| Surface        | Request                                                                                                       | Role                                                              | Deadline behavior                                                                                                                                                        |
| -------------- | ------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Auth APP / ORG | `GET /ceremony`                                                                                               | Attach, redeem, or resume admission                               | Validate at attach, redemption under lock, and resume.                                                                                                                   |
| Auth APP       | `GET /sign/in`, `GET /sign/up`, `POST /sign/toggle`                                                           | Display method choice or switch                                   | Refuse expired attempts. Switch keeps the source deadline through Visa commit.                                                                                           |
| Auth APP / ORG | Passkey page, options, verification                                                                           | Display, issue and consume a challenge, record evidence           | Check before display/challenge/proof consumption and again at evidence commit. Preserve JSON options response.                                                           |
| Auth APP       | Secret GET/POST                                                                                               | Display and verify a Secret                                       | Check before display and after external verification at the evidence commit boundary.                                                                                    |
| Auth APP       | Email Sign in GET/POST/PATCH/DELETE                                                                           | Display, issue/verify OTP, reset OTP step                         | Check all methods. DELETE resets a step and is not cancellation.                                                                                                         |
| Auth APP       | Email Sign up GET/POST, OTP GET/POST/PATCH, birthdate GET/PATCH, email guard GET                              | Display, issue/verify OTP, advance registration                   | Check before every form, delivery, and state advance, including after external verification.                                                                             |
| Auth APP       | Telephone Sign up GET/POST, OTP GET/POST/PATCH, birthdate GET/PATCH, passkey GET/POST/PATCH                   | Display, issue/verify OTP, register credential                    | Check before every form, delivery, challenge/proof use and commit. Preserve JSON options response.                                                                       |
| Auth APP       | Google/Apple OmniAuth POST and callback GET; confirmation/birthdate GET/POST/PATCH/DELETE; provider guard GET | Start provider flow, validate callback, advance registration      | Check before provider start and callback state consumption; recheck after external calls before committing. DELETE step reset is advancing and expires with the attempt. |
| Auth APP / ORG | OIDC handoff GET                                                                                              | Issue result handoff after evidence                               | Recheck the source binding and ceremony under the established lock order before issuing the result.                                                                      |
| Auth APP       | Cancellation POST and sign-up cancellation DELETE routes                                                      | Commit or replay cancellation                                     | Refuse new commits at and after the curfew; allow only a validated replay of an already committed cancellation.                                                          |
| Auth APP / ORG | Ceremony history HEAD                                                                                         | Read-only history probe                                           | Must not refresh, extend or revive an expired attempt.                                                                                                                   |
| Visa APP / ORG | Authorization GET and APP bootstrap GET                                                                       | Consume the existing authorization request and start Auth handoff | Preserve route contracts and check the transaction deadline at its existing owner. This does not extend a later Auth admission curfew.                                   |
| Visa APP / ORG | Confirmation GET                                                                                              | Consume confirmed admission continuation                          | Existing locked confirmation check must reject at and after `curfew_at`.                                                                                                 |
| Visa APP / ORG | OIDC result GET                                                                                               | Consume result and finalize authorization                         | Preserve the registered-RP `303 error=access_denied` after result consumption and local `400` before consumption. Recheck under the finalizer's locks.                   |
| Visa APP       | OIDC toggle GET                                                                                               | Commit Sign in / Sign up switch                                   | Under parent → binding → ceremony lock order, preserve and recheck the original curfew.                                                                                  |
| Visa APP       | OIDC cancellation GET                                                                                         | Finish an already committed cancellation                          | Preserve the existing protocol response after curfew; this does not authorize a new Auth cancellation.                                                                   |
| Visa APP       | Sign-in resolution GET/POST/DELETE                                                                            | Display and commit session resolution or cancel it                | At/after the original curfew, show no actionable form and refuse commit. Preserve cancellation/finalizer contracts.                                                      |
| Visa APP / ORG | Authorization POST                                                                                            | Direct authorization request                                      | Keep the existing direct authorization refusal.                                                                                                                          |

## Safe expiry disclosure

An Auth APP browser request may use the existing localized HTTP 410 expired response only when the
server-side Rails session reference resolves to the same redeemed authentication binding and the
Auth SID cookie is either absent or matches that binding's admitted ceremony. A present, mismatched
SID or missing trusted session ownership receives the generic refusal. Do not infer the attempt or
its expiry from a request parameter.

Preserve `private, no-store`, `no-referrer`, `script-src 'none'`, and session-write suppression on
the 410 response. Expired OTP refusals must not be rendered as an actionable 422 form. Recovery
guidance must not use a request-supplied return URL.

## Acceptance criteria

- AC-1: A valid attempt works immediately before its stored deadline. At and after the deadline,
  Auth renders no actionable Sign in / Sign up form and Visa renders no actionable continuation or
  resolution form.
- AC-2: At and after the deadline, no request sends an OTP, issues or consumes a WebAuthn challenge,
  consumes authentication proof, records authentication evidence, creates an account, switches to an
  actionable successor, or establishes a session. A representative transition held across the
  deadline is refused after acquiring its locks, with zero side effects and unchanged state.
- AC-3: A pre-deadline APP switch works in both directions without resetting `curfew_at`. A switch
  that crosses the deadline creates no actionable successor. A stale request cannot affect a fresh
  attempt.
- AC-4: A reliably identified expired Auth APP attempt returns the safe localized HTTP 410 guidance,
  including after natural Auth SID cookie expiry. A missing or mismatched binding receives a generic
  refusal. Auth cannot commit a new cancellation at or after the curfew; validated replay and Visa
  completion of an already committed cancellation remain available and never grant authentication
  access.
- AC-5: No deadline JavaScript, new expiry field, Base/RP changes, established-session/token
  lifetime change, sign-out change, or OAuth/OIDC contract change.

## Verification

Use the owning database clock. Cover immediately before, exactly at, and immediately after the
deadline; naturally absent and present mismatched SID cookies; both APP switch directions; and a
lock acquired before but released after the curfew. Assert response status/body/headers and
unchanged workflow state, cookies, evidence, deliveries, challenges or sessions as appropriate.

Run focused Auth APP/ORG and Visa Ruby request/service tests, the lifecycle and static
authentication guards, and an isolated browser flow that advances the database deadline after
opening the page and then sends its next GET or POST. Run changed-file RuboCop, Brakeman, ERB lint,
and JavaScript checks if the corresponding files are touched. Record exact commands, test results,
`git rev-parse HEAD`, and whether unrelated uncommitted changes were present in an evidence record.

## Related decisions

- [Auth-to-Visa continuation protocol](../../adr/sign-in-path-continuation-protocol.md)
- [Sign in / Sign up handoff](../../adr/sign-in-first-and-sign-up-handoff.md)
- [Root login establishment boundary](../../adr/root-login-establishment-boundary.md)
- [Authentication flow integrity](../../docs/checklists/authentication-flow-integrity.md)

## Current evidence

The combined request and service suite and the isolated Chromium case passed. See the
[verification record](../../evidence/2026-11-25-auth-visa-ceremony-expiry-K2F8.md) for commands and
limits. The Auth-to-Visa switch request test verifies refusal at the original deadline, with no
successor and no change to the source binding or ceremony.
