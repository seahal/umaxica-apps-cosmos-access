# Base Org dashboard logout return

Access was at `70ca1a1a0` and Governance at `c1b771c62`. Both development worktrees contained other
changes. The browser used a disposable Chromium profile with development-only virtual WebAuthn
credentials.

The ordinary dashboard form sent `/dashboard` as the same-origin referrer. In two runs the Visa
cancel decision preserved the original Base session and returned the browser to `/dashboard` with
`200`. This supplements the legacy sign-out page test, which returned to the fallback `/` when the
full referrer path was unavailable.

After the stop decision, one run returned `404` at the canonical Base completion request. The Visa
confirmation was `303` and the Base back-channel receiver was `200` in that run. The repeat returned
`200` at completion. The following protected dashboard request redirected to `/sign`.

On the repeat, Chromium observed a Rails session Set-Cookie on the first Base completion `303` for
both decisions. The subsequent canonical completion response emitted none. Cookie values were
compared in browser memory and were not printed or retained. The first completion response received
the same Rails session cookie as the logout-launch response. The canonical request carried the value
written on the first completion response. The source of the intermittent `404` was not proven. The
intermediate cookie write fails the no-session-write requirement on the delegated logout return
path.
