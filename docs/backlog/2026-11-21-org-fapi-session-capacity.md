# Define Org FAPI behavior at the operator session limit

Status: Owner decision required. The approval for a new FAPI resolution
child table applies to App only.

The shared result finalizer goes directly to root issuance for Org.
Only the App branch checks the ordinary cap and admits interactive
session selection. The OperatorToken model defines an ordinary cap of
two and validates a total ceiling of three. That validation can reject
creation at the ceiling, but does not implement the ordinary cap in the
Org FAPI result path or offer a choice of which session to end.

The [root login ADR](../../adr/root-login-establishment-boundary.md)
previously approved user-selected session replacement for Org at its
then-current limit of one. The [App gap work order](../../plans/2026-11-20-app-sign-flow-gap-work-order.md)
later records Org's limit as two with a total ceiling of three. The old
screen and waiting-state rules were written for the prior flow.

Confirm the Org FAPI continuation route and persistence before
implementation. The prior decision supplies the selection UX. The
currently approved App child table and abandoned-attempt replacement
rules do not authorize an Org schema change. The implementation should
bind the choice to the browser and atomically stop only the selected
root and issue the authorization code. Verify one below the ordinary
cap, at the cap, and at the total ceiling. Verify that replacing or
refusing an attempt leaves unrelated roots untouched.
