# Email and telephone OTP resend count limit

Status: Deferred; recorded at the user's request on 2026-11-29. No implementation change is
authorized by this entry. The user intends to tighten this after the OTP implementation is
consolidated. Related:
[`2026-10-22-sign-in-otp-resend-limits.md`](2026-10-22-sign-in-otp-resend-limits.md),
[`2026-10-22-sign-up-confirmation-resend-limits.md`](2026-10-22-sign-up-confirmation-resend-limits.md),
[`2026-10-22-step-up-email-otp-delivery-limits.md`](2026-10-22-step-up-email-otp-delivery-limits.md),
[`2026-10-22-telephone-sign-up-delivery-limits.md`](2026-10-22-telephone-sign-up-delivery-limits.md),
[`2026-11-23-otp-secret-and-rate-limit-abuse-hardening.md`](2026-11-23-otp-secret-and-rate-limit-abuse-hardening.md).

## Intended rule

Within one OTP ceremony, a code may be resent at most three times after the first delivery. A fourth
resend is refused, and the user starts a new ceremony. The rule applies to every email and telephone
OTP purpose: sign-in, sign-up, first-method enrollment, contact registration and Base App Step-Up
email. It is separate from the existing 30-second resend wait and the five-failure verification
budget.

## Current state observed on 2026-11-29

- Resend wait is 30 seconds in `EmailOtpPolicy::SEND_COOLDOWN`, `TelephoneOtpPolicy::SEND_COOLDOWN`
  and `BaseStepUpEmail::RESEND_WINDOW`. Base App Step-Up email gained a resend button on that date.
- No purpose limits the number of resends within a ceremony. Verification failures are limited to
  five (`MAX_OTP_ATTEMPTS`, `BaseStepUpEmail::MAX_ATTEMPTS`), and resending does not reset them.

## Follow-up when selected

- Prerequisite: OTP timing values are consolidated into one shared policy (the 10-minute code
  lifetime unification requested on 2026-11-29).
- Decide where the resend count is stored for each purpose (ceremony row or OTP challenge row).
  Represent it as a NOT NULL counter, and make concurrent resend requests unable to exceed the
  limit.
- Show the user that no more resends are available and how to start again. Disclose no internal
  counters (`DESIGN.md` in Governance).
- Test resend counts 2, 3 and 4 for each purpose, together with the 30-second wait boundary and the
  failure budget.
