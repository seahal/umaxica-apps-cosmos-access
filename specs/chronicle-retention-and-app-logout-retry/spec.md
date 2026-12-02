# Chronicle retention and Visa APP logout retry

Status: implementing

- AC-1: Chronicle seed replay restores the migration-owned security and compliance rows while
  preserving existing policy settings. The development delivery job can deliver the existing
  pending OP APP events.
- AC-2: A validated Visa APP GET with a new state and matching RP, return and hint context can
  replace an abandoned confirmation, including an unbound one. Any existing root, device and grant
  binding must match. A stale form cannot confirm the replacement. Authority changes still require
  the CSRF-protected confirmation POST and its existing checks.
- AC-3: Invalid navigation and conflicting session or RP context remain forbidden.

GET-time refresh and the availability of Cancel when the OP access cookie is missing are outside
scope.

See [local verification](../../evidence/2026-12-01-chronicle-retention-and-app-logout-retry-R8K4.md)
for the acceptance results and the remaining signed-in fixture coverage.
