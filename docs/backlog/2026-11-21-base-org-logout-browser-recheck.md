# Recheck Base Org logout in a browser

Status: Open. Requires a development Operator passkey and an Org browser session.

The [Chromium dashboard trial](../../evidence/2026-11-20-base-org-logout-dashboard-return-W7K2.md)
observed cancellation returning to the original dashboard and preserving the RP session.
After confirmation, one completion returned 404 and the repeat returned 200, with protected
navigation requiring sign-in. That trial predates the current Base logout entry. Governance's
[automated regression](../../evidence/2026-11-21-sign-flow-regression-Z6T4.md) covers the return
handler but does not establish the result of browser navigation through Jump.

- Start from the Org dashboard. Check that Visa's first confirmation loads without a reload in
  Chromium and Firefox. Record the first response if the browser receives 403.
- Cancel and verify that the original Org dashboard and the same session remain usable.
- Start again and confirm. Verify that Base completion returns 200 and protected navigation
  requires sign-in. Check that a replacement Base session in another tab survives the old return.
- Record revisions, browser, response status, and cookie presence only. Keep credential values,
  tokens, state and subject identifiers out of the evidence.

Keep [recovery after Visa refusal](2026-11-21-base-local-sign-out-after-visa-refusal.md)
under separate review.
