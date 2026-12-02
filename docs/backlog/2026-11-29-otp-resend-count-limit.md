# Email and telephone OTP resend count limit

Status: Implemented and database-verified on 2026-12-01. Related:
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

## Implementation

The shared `ContactOtpTimingValue::RESEND_LIMIT` is three. Email, telephone, and Step-Up challenge
owners atomically consume a resend slot under their existing row locks; failed delivery consumes the
slot. Historical ceremony rows are treated as already exhausted because their prior resend count
cannot be reconstructed. The first-email enrollment flow now has a resend route and UI. All affected
flows refuse another resend and direct the user to start a new ceremony without disclosing a
remaining count. Resending does not reset verification failures.

Boundary and concurrency tests were added for ceremony OTPs, along with Step-Up and enrollment
controller coverage. The focused OTP, resend, cooldown, failure-budget, delivery and controller
regression group passed against the disposable PostgreSQL test cluster (141 runs, 3,430 assertions).
