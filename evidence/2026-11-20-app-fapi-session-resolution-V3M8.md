# App FAPI session-limit resolution

The owner approved a separate App FAPI resolution child table on 2026-11-20. Org storage and routing
stay unchanged. Visa now offers a server-rendered selection screen when a verified App authorization
arrives at capacity. A stale choice is rejected and only the selected roots can be stopped.
Authorization code and root issuance commit with the selected stops. An App-wide Governance
revocation committed after authentication invalidates the waiting authorization.

The local test database applied the new empty table migration. The checked-in schema delta comes
from the before/after Rails dumps. The global drift checker reported existing repository/test
database differences across fifteen snapshots, including other App schema differences. No unrelated
schema changes are included.

The focused Rails suite passed 51 tests and 643 assertions across Visa results, App resolution, App
finalization, authority stops and Governance revocation. ERB lint passed. Chromium with JavaScript
disabled verified the Rails-rendered synthetic screen at 390, 768 and 1440 px. The real external
browser flow and live RP notifications were not verified.
