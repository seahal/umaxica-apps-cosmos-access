# Reconcile Auth entry classifications with FAPI ceremonies

Archive note: closed and archived on 2026-11-23 (duplicate superseded by `docs/backlog/2026-11-21-auth-sign-entry-classification.md`).

Status: Open — follow up with App gap item 7.

The Access CI route guard stops at `Auth::App::BaseFapiAdmissionsController`
because the controller does not expose `sign_entry_classification_overrides`.
The App and Org FAPI admission controllers inherit directly from the root
application controller and use the shared admission concern. The classification
guard expects every reachable Auth controller to declare its availability scope.

Review each reachable Auth action against the
[Sign Entry Sentry ADR](../../../adr/sign-entry-sentry.md) and the
[availability coverage backlog](../../../docs/backlog/2026-11-20-auth-visa-flipper-coverage.md).
For an admission that can start either flow, derive the intent from the verified
admission binding. Confirm separately which exits and re-verification routes
are outside the primary sign-in and sign-up switches. Verify static declarations
and refusal at runtime, including disabled flows and cancellation. Keep this item
open until the guard can enumerate every reachable action and the applicable
availability checks pass.
