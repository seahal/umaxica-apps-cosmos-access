# App session-limit resolution after the FAPI cutover

Status: Owner decision required (2026-11-20). Source:
`plans/2026-11-20-app-sign-flow-gap-work-order.md`, item 1.

The legacy resolution table requires a `ClientSignInFlow` parent. Its issue, selection, completion,
cancellation and actor lookup methods deliberately raise `GovernanceLookupUnavailableError`. The
current FAPI finalizer instead works from the Visa authorization transaction and Auth admission
evidence in the App writer database. It has no legacy parent or local Governance actor to pass to
those methods. Connecting the legacy controller alone would fail closed.

Should the existing resolution table be adapted to accept a FAPI authorization parent, or should the
earlier hold on a separate FAPI resolution table be reconsidered? Either design needs a durable
browser-bound pending proof, absorbing cancellation, exactly one waiting attempt per subject, and
atomic session stop and code issuance.

The App cap of three ordinary sessions (four at the model ceiling) is enforced by model validation.
Concurrent root creation may exceed it. Serialize all root issuance for the same subject on the
realm writer, or enforce the ceiling in the database, as a separate change.
