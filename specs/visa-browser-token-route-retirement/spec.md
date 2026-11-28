# Visa browser token route retirement

Status: verified (local retirement acceptance, 2026-11-27). See
[verification evidence](../../evidence/2026-11-27-visa-browser-token-route-retirement-VR01.md) for
the broader suite failures outside the retirement scope.

APP and ORG resolve the Visa browser session on the server, so neither realm needs a separate
browser token check or refresh API. Remove both routes without aliases. Keep the DBSC browser
protocol, OAuth grant refresh, RP session behavior, and persisted data outside the retirement.

- AC-1: The APP and ORG route inventories expose neither legacy browser token operation and still
  route `POST /dbsc/session` to their respective DBSC controllers.
- AC-2: A valid Visa refresh cookie rotates a root when the access cookie is missing. For
  `base-app-ww`, a real ID token hint for the same device and a 43-character state reach the OIDC
  logout confirmation, using the replacement root.
- AC-3: The retained routes preserve APP/ORG isolation, refresh replay detection, DPoP and DBSC
  refusal paths, DBSC registration and bound-cookie renewal, and the browser cookie size limit.

Verify AC-1 through the route and runtime ownership guards, AC-2 through the hinted logout
integration test, and AC-3 through the owning request suites for browser refresh, realm isolation
and DBSC. The [DBSC completion spec](../visa-dbsc-completion/spec.md) retains browser
interoperability and RP DBSC as separate work.
