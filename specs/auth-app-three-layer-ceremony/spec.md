# Auth App three-layer ceremony binding

Status: verified

The requested Auth App change restores durable method progress and binds each step to the
admitted browser and the exact persisted phase. Governance remains the evidence issuer. Its
implementation, Visa session issuance, and Auth Org behavior remain outside scope.

- AC-1: An admission that has started a method refuses entry, toggle, and other methods.
  An existing-account registration refusal allows its initial Sign In entry without evidence.
  Successful registration uses the shared OIDC completion handoff.
- AC-2: A step requires agreeing admission, browser locator, and signed phase, generation, and
  expiry. OTP steps also require a live OTP transaction.
- AC-3: A rejected read does not mutate state. An authenticated write with a valid signed
  binding for the same live flow but the wrong phase halts that flow. An invalid, missing, or
  foreign binding cannot halt a flow.
- AC-4: A valid method cancellation ends the flow, its OTP or social candidate, the Auth ceremony,
  and the OIDC authorization. It clears browser state and returns through Visa with a 303. Old URLs
  are refused.
- AC-5: Update the lifecycle inventory and diagrams and verify the public HTTP behavior,
  concurrent starts, Rails tests, Ruby lint and ERB lint.
- AC-6: Commit local preparation before calling Governance for Email OTP commit, Secret and
  Passkey Sign In verification, and Telephone registration start and credential commit.
  Revalidate Admission, curfew, and the prepared Flow under lock before local progression.
  A stale backend result cannot mutate the current Flow. Turnstile and Governance HTTP requests run
  outside admission row locks.
- AC-7: Governance responses carry a non-negative authentication epoch for all four automatic
  Sign Up handoffs. Visa retains sole root-session issuance authority.
- AC-8: A Secret typo can retry only within the same browser's flow, with the same rate limits
  and minimum response budget.

The requested stale-phase refusal supersedes stale-handle recovery for this scope only.
Historical Sign In rows retain the explicit legacy phase and do not carry an inferred admission.

## Verification disposition

The focused Rails verification, including cancellation, phase replay, automatic handoff,
Secret retry, and the current Visa issuance boundary, is recorded in
[verification evidence](../../evidence/2026-12-01-auth-app-unified-completion-A6U2.md).
No live Governance or Acme verification was performed.

The owner confirmed on 2026-12-01 that this change follows the 2026-11-30 amendment to
[Sign-up Finalization in Auth](../../adr/sign-up-finalization-in-auth.md), which
distinguishes new-account completion from an existing-account answer. The former uses the shared
OIDC handoff without displaying a second Sign In page. The latter alone gets the registration
Sign In entry marker and does not record authentication evidence. Local phase transport uses the
signed `fb` parameter specified for this change.

The PostgreSQL race tests exercise the production Admission claim writers for competing Email and
Passkey Sign In and competing Email and Telephone Sign Up. They observe the contender waiting on
the database lock before committing the winner and check that the loser receives `method_started`
without creating a second Flow.
