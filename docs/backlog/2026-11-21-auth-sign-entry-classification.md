# Reconcile Auth sign-entry classifications with FAPI ceremonies

Status: Open. Coordinate with the per-method availability work in App gap item 7.
Step-up remains a separate rollout.

The route guard test now reports all undeclared actions. The list includes
App and Org FAPI admission, the method selection screens, and App registration
and sign-in controllers. These routes do not all use the legacy classification
callback. Some enforce availability directly, including App passkey options,
email and telephone registration entry, and social OAuth entry. Adding a
declaration alone would not establish equivalent runtime enforcement.

For FAPI admission, the verified authorization transaction and admission
binding determine the flow. The first attachment, confirmed redemption and
redeemed resume all need an explicit availability policy. Redemption currently
resolves the intent after consuming the admission reference. If admission
must refuse a disabled flow, resolve the intent from the validated binding
before consuming the reference or rotating the Auth session. Preserve the
current browser and parent checks. Keep request parameters out of the intent
decision.

For credential routes, map entry, continuation, cancellation and provider
callbacks separately. Existing email OTP continuations can proceed with
already-issued OTP state. Decide whether switching off a method stops only
new ceremonies or also refuses the outstanding continuation before replacing
those checks. Add App and Org coverage for the supported methods, including
refusal without consuming the parent, and rerun the static route guard.

## Org registration availability

The development Org `GET /sign/up` returned 503 with no-store.
Its route is explicitly mapped to `Auth::Org::UnavailableCeremoniesController`,
whose actions return 503 and whose classification states that the
credential integration is unavailable. Entra start and callback also
use this controller. Changing an availability flag does not provide
Org registration or Entra sign-in. Product onboarding still needs to
respect the pre-provisioned Operator contract in the Org Entra ADR.
