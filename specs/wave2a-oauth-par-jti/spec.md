# Wave 2A OAuth, PAR, and access token hardening

Status: verified

Preserve browser authority while tightening App and Org RP token exchanges.

- AC-1: A fully authenticated replay of a redeemed sign-in code stops only the grant created by that
  exchange. Store the transaction and grant IDs in a realm-local one-to-one record in the original
  issuance transaction. Existing redemptions without a link remain rejected without stopping
  authority. With the rows present, the replay deadline is strictly before code expiry plus
  15 minutes according to the writer database clock.
- AC-2: Refuse and audit authenticated Step-Up replays. The borrowed grant, root, and existing Step-Up
  token lifetimes remain intact. Audit rejected exchanges with fixed reason codes and safe metadata.
- AC-3: Initial silent PAR success redirects with the code. Store a code-free `invalid_request_uri`
  callback for its same-browser retry. Interactive and Step-Up redirects keep their original retry
  behavior. Foreign browsers cannot read any retry location.
- AC-4: Give each RP access JWT a fresh identifier. Readers enforce the signed grant identifier, issuer,
  audience, client, subject, lifetime, and sender constraint. Live legacy JWTs remain compatible.
  RP revocation remains grant scoped with generic success for invalid targets.

Out of scope: refresh token rotation, browser root JWT identity, cross-repository API changes, and
Wave 2B or 2C. Verify App and Org replay isolation and the deadline boundary, raw PAR storage and
browser binding, token issuance and reader compatibility, and the single authority-stop writer.


## Verification mapping

| Acceptance | Test evidence |
| --- | --- |
| AC-1 | App passkey authorization controller exchange and Org code redemption, cutoff boundary, credential mismatch, retained root, and newer grant. |
| AC-2 | App and Org Step-Up controller flows and the Org code redemption test, including the Chronicle replay event. |
| AC-3 | App and Org silent PAR controller cases use raw PostgreSQL receipt reads. PAR controller and consumer suites cover other handoff behavior and browser isolation. |
| AC-4 | Org code redemption compares JTIs across initial exchange, refresh, and Step-Up. App and Org endpoint suites exercise new and legacy JWTs and grant stops. |

Commands and results are retained in the
[Wave 2A verification record](../../evidence/2026-11-24-wave2a-oauth-par-jti-R4Q8.md).
