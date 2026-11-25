# Development App Visa root session hygiene

Status: Open. Sign-out behavior is unchanged.

The App limit counts currently usable, unrotated Visa roots for the account. A successful sign-in in
a fresh browser context can create a root. Closing the tab, discarding the browser profile, or
clearing cookies ends neither the root nor its grants. The root remains eligible until its
server-side deadline or an explicit stop. Repeated browser trials can therefore hit the limit even
when the tester has no usable browser session left. Abandoning the selection page itself creates no
additional root.

The normal Base sign-out with a login hint asks Visa to confirm. A confirmed Visa logout stops the
original root and its grants. Cancelling, abandoning the confirmation, or failing before Visa
commits the stop leaves the root active. The Base local fallback revokes the RP session and may
revoke its own grant via OAuth token revocation. Grant revocation leaves the parent Visa root
active. Losing access to the Base dashboard is insufficient evidence of a Visa stop.

Development follow-up is to define a disposable-account verification procedure and report an
aggregate count of usable roots before and after testing. Use the existing confirmed stop operation
for the test account when ownership can be established. Bulk cleanup, shortened lifetimes, logout
changes and live-account changes are outside this item.

Sources include `SignOidcLogout#perform_oidc_end_session_logout`,
`AuthenticationLogoutCurrentSession#stop_authority!`, the App finalizer's active-root query,
`OidcTokenRevoker` and Governance's `OidcRpLogoutLauncher`.
