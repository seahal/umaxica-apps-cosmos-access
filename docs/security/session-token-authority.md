# Session And Token Authority

## Current Access ownership

Visa APP and ORG are the only local OpenID Provider and Authorization Server surfaces. Visa owns
their OP device/session state, root and grant authority, and OIDC token issuance, refresh,
revocation, and logout.

Auth APP and ORG own credential-ceremony continuity. Auth does not issue a general login session, OP
refresh token, downstream token, or session-bound step-up freshness. Credential evidence becomes
authority only when the owning session authority validates and commits it.

Access does not provide local Browser RP routes for Base, Core, Warp, Palm, Edit, Tech, or other
external relying parties. Visa's external RP client registrations remain available. Each RP owner
controls its callback, host-local session and cookies, access/refresh credential storage, and local
logout completion. A Visa OP cookie never authorizes mutation of an external RP session, and an RP
credential never substitutes for the Visa OP session.

Models, migrations, and database connections associated with removed RP surfaces remain pending the
separate model/database report. Persisted history does not establish that an RP route, controller,
session writer, or token issuer remains active in Access.

Principal-wide Visa authority stops record a realm-local authentication-epoch cutoff.
Browser-session resolution reads the matching cutoff on the writer and refuses a root only when its
local `authentication_epoch` is lower than the cutoff; equality remains eligible. APP and ORG OIDC
result finalization also checks matching `all_sessions` Governance receipts committed at or after
the authentication event, along with the authority-stop cutoff, before issuing a root. APP applies
the same check before admitting a session-resolution flow. These checks govern Access's local
session authority and do not change external ORG JWT claims.

## Step-up evidence

Auth may perform an admitted credential ceremony, but successful ceremony output is evidence only.
The authority that owns the affected session and protected operation must validate the evidence,
recheck current policy, and commit any freshness state. Access does not create an external RP
session or make an external RP's step-up decision.

## Historical decisions

Older Acme/Core/Sign and Base/RP authority descriptions are preserved in accepted decisions and
dated records. They do not change the current local ownership above. See the
[Visa OP host decision](../../adr/visa-op-host.md), the
[external RP registration boundary](../architecture/base-auth-seven-rp-boundary.md), and the
[logout contract](logout-session-management.md).

## Base App refresh credentials after step-up

A successful Base App step-up code exchange returns a successor refresh credential for the existing
OP grant. Visa stores its digest through the existing grant's expiry. The current credential remains
valid until the confidential RP completes a refresh with the successor. A lost exchange response
therefore leaves an already signed-in RP able to refresh. The first successful refresh with a
successor makes it current under the device, root, and grant locks. Independently issued successors
are kept until used or expired so concurrent code exchanges can finish at the RP in either order. A
stopped grant disables every credential for it. Base Org step-up retains its existing ID and access
token response.
