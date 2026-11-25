# Complete Flipper coverage for Auth and Visa availability

Status: Open (2026-11-20). Access only. Current controls and their operating procedure are in the
[Auth and Visa availability playbook](../runbooks/auth-visa-availability-flags.md).

## Findings

- App sign-up and sign-in each have a shared availability flag. Google and Apple also have
  individual provider flags that cover both flows. Email and telephone sign-up and email OTP,
  passkey, and Secret sign-in have no independent method flags. Confirm the required granularity
  before adding flags, including whether a provider's sign-up and sign-in must be independently
  stoppable.
- Some in-progress requests do not recheck the flow or provider flag. Examples are OTP resend and
  verification, verification of an issued passkey challenge, and Google/Apple provider callbacks.
  Org's normal passkey challenge does not apply the Org sign-in flag. The
  [Sign Entry Sentry ADR](../../adr/sign-entry-sentry.md) calls for covering direct requests,
  resumes and finalization. Its rules for expiry, already registered accounts, and races with a
  concurrent toggle still apply.
- Auth FQDN flags are enforced by a controller callback. Some App email, telephone, and Secret
  controllers do not use it. Google and Apple middleware handles OAuth start and callback before
  controller dispatch and does not read the Auth FQDN flag. Visa's main endpoints are gated, but the
  sensitive admission API does not apply the same FQDN flag before authentication. Health probes
  remain exempt.
- In the Access audit, 21 of 25 tests passed. Two sign-in entry tests received HTTP 400 where they
  expected 503. Two Auth controller tests received `Cache-Control: no-cache` where they expected
  `no-store`. See [the response tests](../../test/integration/default_no_store_auth_test.rb).

## Acceptance for the follow-up

- In an isolated environment, verify App sign-up for email, telephone, Google, and Apple, and
  sign-in for passkey, email OTP, Google, Apple, and Secret. Test the option in the chooser and the
  direct endpoint after each applicable flag is disabled. Check that the affected method refuses new
  work without issuing a challenge, queuing an OTP, or redirecting to a provider. Check that
  unaffected methods and the opposite flow still work where the flag's scope permits.
- Start each flow before switching it off. Verify resend, credential verification, external
  callbacks, and handoff or finalization against the ADR. Include Org's normal passkey path and keep
  approved recovery and cancellation behavior reachable at the flow level.
- Verify Auth and Visa host flags separately for App and Org. Cover middleware, controllers,
  registered callbacks, machine/API endpoints and the health exemption. Verify `503` and
  `Cache-Control: no-store` on stopped application endpoints, and confirm the opposite realm stays
  available. Check OFF, unset, Flipper storage failure and restoration of the prior state.
