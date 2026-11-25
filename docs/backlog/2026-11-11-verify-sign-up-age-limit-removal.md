# Re-verify the Sign-up Age Limit Removal (2026-11-11)

Owner: Access, with Governance review. Status: App email boundary verified. Birthdate contract
review pending.

## Context

`adr/sign-up-one-day-minimum-age-and-feature-level-age-restrictions.md` (accepted 2026-10-28,
implemented 2026-10-30) replaced the 16-year (`.app`) and 13-year (`.com`) sign-up thresholds with a
one-day minimum: a birthdate is accepted when it is before today. The owner asked on 2026-11-11
whether old constants remain and wants the whole area checked again.

## Observed on 2026-11-11 (code reading only; nothing run)

- `app/policies/sign_up_eligibility_policy.rb` accepts a birthdate when `birthdate < today`; it
  serves `app` and `org` only.
- No 13 or 16 year threshold was found in `app/`, `lib/` or `config/`.
- `13` and `18` remain only as sample values in `test/models/concerns/has_birthdate_test.rb` and
  `test/services/age_eligibility_test.rb`.
- `valid_sign_up_birthdate?` in `app/controllers/concerns/sign_up_sequence_controller_support.rb`
  still calls the policy; `HasBirthdate#birthdate_not_future` overlaps with its only condition.
- `AgeEligibility.minimum_age_reached?` and `HasBirthdate#minimum_age_reached?` may now have no
  non-test caller.

## To verify

1. Search documentation and copy for stale statements: `docs/policy/signup-eligibility.md`,
   `docs/design.md`, `config/locales/**` (the `sign.shared.birthdate.*` and age copy), checklists,
   Mermaid diagrams and QA documents; also the Edge and front-end sources outside this repository
   that may show "16" or "13" in sign-up screens.
2. Run the sign-up birthdate tests at the boundaries: yesterday accepted, today refused, tomorrow
   refused, missing, malformed, and leap-day values.
3. Decide whether `AgeEligibility.minimum_age_reached?` and the matching `HasBirthdate` method are
   kept for a future feature-level age rule (ADR decision 5) or removed as unused.
4. Confirm that no COM sign-up age code remains anywhere (`.com` is retired).

Record the result in `evidence/` and update this entry.

## Verified on 2026-11-19

The App email registration controller and Governance registration policy both accept yesterday
(including February 29) and reject today, tomorrow, missing input and malformed text. No 13- or
16-year rule was found in the active App email path or in the local Edge sign-up copy search. The
feature-level age helpers remain separate. See
[the verification record](../../evidence/2026-11-19-app-email-birthdate-boundary-F7Q3.md).

The older policy documentation allows calendar-impossible dates in YYYY-MM-DD form. App email
registration currently parses an actual calendar date on both sides of H1. Confirm the intended
contract before changing that behavior or the older policy. Other sign-up methods and deployed
surfaces were not exercised.

## Birthdate contract review (2026-11-21)

Review the proposal to restore the legacy contract across Access and Governance. A structurally
valid past birthdate such as `2026-02-30` should be accepted by App registration and persisted
verbatim. Under the legacy rule, eligibility compares the first day of the following month
(`2026-03-01` in this example) with the service date. The stored and displayed value remains
`2026-02-30`. See [the legacy contract](../policy/signup-eligibility.md#age-calculation-for-feature-rules).

Before implementation, review the input and handoff contracts for email, telephone, and Google
registration in Access, and the registration-start and persistence boundaries in Governance.
Agree on the service-date comparison and how each browser form can submit a structurally valid
date that a native date input cannot represent. Record the agreed contract before making changes.

After approval, verify each affected path end to end with `2026-02-30` and a service date after
`2026-03-01`. Confirm successful registration and an exact stored and displayed string. Cover the
day before, the day of, and the day after the effective date, plus malformed input and ordinary
dates at the existing yesterday/today/tomorrow boundary.
