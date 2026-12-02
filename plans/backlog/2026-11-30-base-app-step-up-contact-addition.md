# Base APP Post-Step-Up Email and Telephone Addition

Recorded 2026-11-30. Status: backlog. Split out from APP `NORMAL` passkey sign-in stabilization so
lockout prevention and contact-status alignment land first.

## Problem

Currently in `umaxica-apps-cosmos-cockpit`, a signed-in APP `Client` who is no longer eligible for
first-method bootstrap (`StepUpBootstrapEligibilityQuery`) cannot add an email address or a
telephone number in Base APP settings, even after completing passkey (or other) step-up:

- `Base::App::Identity::EmailsController#new` / `#create` delegates to
  `Base::App::Identity::BaseController#first_method_resource_addition`, which checks step-up and
  then unconditionally renders `render_credential_unavailable` once bootstrap is no longer
  eligible (for example, after a social-signed-up user enrolls a passkey first).
  `EmailsController#emails_index_props` also renders `add_unavailable_message` outside bootstrap.
- `Base::App::Identity::TelephonesController#new` / `#create` (and `#edit` / `#update` / `#destroy`)
  always calls `unavailable_telephone_operation` -> `render_credential_unavailable`, and
  `#telephones_index_props` renders `add_unavailable_message`.

Because APP passkey sign-in is identifier-first (requires a verified, effective email address or
telephone number), a social-signed-up `NORMAL` user who registers a passkey before adding a contact
cannot later add a verified contact to enable passkey sign-in. This is also a prerequisite for
`plans/backlog/2026-11-30-app-advanced-security-mode-eligibility-and-fallback.md`, which requires
both a verified effective email address and a verified effective telephone number to enable
`ADVANCED`.

## Target Behavior

1. Allow a signed-in APP `Client` in `NORMAL` (and `ADVANCED` when adding or replacing contacts)
   to initiate and complete verified email addition and verified telephone addition after ordinary
   step-up verification, using the Auth ceremony and Governance contact-binding finalization
   boundaries (`adr/identity-resolution-and-credential-binding.md`).
2. Keep the one-effective-email-per-Client and one-effective-telephone-per-Client cardinality and
   atomic replacement semantics under the `Client` writer lock.
3. Persist finalized contacts with `ClientEmailStatus::VERIFIED` /
   `ClientTelephoneStatus::VERIFIED` (not `VERIFIED_WITH_SIGN_UP`) and `binding_finalized_at` set,
   with matching `ClientContactAuditOutbox` intents.
4. Keep first-method bootstrap (`StepUpBootstrapEligibilityQuery`) scoped strictly to accounts with
   no prior step-up method.

## Verification Required Before Delivery

- Integration tests covering:
  - social-signed-up `NORMAL` user -> passkey enrollment -> passkey step-up -> email addition ->
    identifier-first passkey sign-in with that email;
  - email-signed-up `NORMAL` user -> step-up -> telephone addition -> identifier-first passkey
    sign-in with that telephone;
  - step-up refusal, stale/replayed ceremony rejection, and uniqueness conflict handling under
    concurrent addition.
