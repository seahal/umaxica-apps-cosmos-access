# Verify App session selection after an abandoned sign-in

Status: Open — requires an operator with a development passkey in two browser profiles.

The ordinary at-capacity sign-in reached the Base dashboard in development. Automated tests
cover replacement and the stale selection refusal. The complete abandoned-selection scenario
still needs a real browser run. See the
[existing evidence](../../evidence/2026-11-21-app-session-resolution-recovery-8N4Q.md).

## Browser verification

1. Use a dedicated development account with the same passkey available in two isolated browser
   profiles. Confirm that the account has three active App Visa roots and identify an existing
   development session that may be stopped.
2. From the first signed-out profile, start at Base App `/sign?ri=jp`. Complete passkey
   authentication and leave Visa's `/sign/in/resolution` open without submitting.
3. From the second signed-out profile, repeat the sign-in. Visa must open a fresh selection
   screen. Reopen the first screen and verify that it explains the attempt was replaced.
   A stale submission must be refused, with no root stop and no code issuance.
4. In the second profile, choose exactly one existing session. Verify one stop for that
   selection, successful token exchange, a Base callback returning 303, and a signed-in
   dashboard returning 200. Verify the other existing roots remain active.
5. Check the selection screen at phone, tablet and desktop widths. Append the observed result
   to the linked evidence with revisions, browser, viewport, HTTP statuses and aggregate
   counts. Keep cookies, tokens, codes, state, subject identifiers and personal data out of it.

Keep this item open until the browser run has been observed and recorded.
