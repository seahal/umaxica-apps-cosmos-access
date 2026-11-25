# Decide App telephone sign-up Secret presentation

Status: Owner decision required. Source: sign-flow cleanup work order, C4.

At `308af3589`, the telephone sign-up Secret routes handled a server-generated issuance tied to the
signup flow and its passkey registration. The user could view the presentation once, confirm storage
if codes were issued, reattempt after a failed presentation, or cancel. Confirmation cleared the
passkey requirement and continued registration.

The current App telephone path verifies the passkey, commits the account through Governance's signed
API, and returns to sign-in. The old Secret endpoints still refuse the request.

Owner decision needed: keep the endpoints reserved, rebuild the presentation as part of
registration, or remove the endpoints. A rebuild requires deciding whether storage confirmation
blocks account creation and how an interrupted presentation is invalidated.
