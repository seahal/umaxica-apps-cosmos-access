# Sign Entry Availability rename

Baseline: Access `06a12d601`. Compared the current email sign-up against `308af3589`,
including the email entry controller, OTP controller, and checkpoint UI. The current implementation
follows the same email proof, birthdate, and passkey stages with server-side OTP verification,
resend cooldown, and explicit cancellation. It uses the browser-bound Auth ceremony and signed
Governance registration handoffs in place of the former local identity writes.

The sign entry availability resolver, state value, enforcement concern, and tests use the names
in the terminology ADR. The four Flipper keys and the ALLOWED/BLOCKED states keep their
existing values. There are no changes to routes, credentials, or stored flag settings.

The resolver, feature flag registry, and verified-parent classification checks passed (10 tests,
104 assertions). Rails eager loading passed. The full classification suite reported one error
in 18 tests. The newer Base FAPI Auth admission controller has no classification declaration.
The enforcement concern also has no active controller call sites after the split. The rename
therefore does not establish runtime enforcement on the FAPI path. End-to-end stop and resume
require restoring the enforcement points on the current controllers and checking the boundary
with Governance.
