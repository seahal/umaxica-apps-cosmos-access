# Define Org FAPI behavior at the operator session limit

Status: Resolved on 2026-12-01 by enforcing the existing two-session Org ceiling in the regular Visa
OIDC result path and refusing a third ordinary session. The pending Base Org reservation path keeps
its separately approved capacity of one.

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

The 2026-12-01 implementation does not add an Org-specific FAPI resolution table or stop another
root: the ordinary third-session attempt fails closed. The regular result finalizer acquires the
subject advisory lock before checking capacity and issuing the root/code, so simultaneous requests
cannot pass the same stale count. The coordinated Base Org reservation path remains independently
limited to one pending reservation. Boundary tests cover the first and second ordinary roots and
refusal of the third; a two-connection completion test covers the race.
