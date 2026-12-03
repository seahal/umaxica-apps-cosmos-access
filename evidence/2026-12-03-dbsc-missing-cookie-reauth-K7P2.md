# DBSC missing or expired cookie does not risk-stop the Visa root

HEAD: `5a802c056e06a4abb0482b0879d42751852cd1d0` (uncommitted changes on top).

## Change

`verify_browser_refresh!` raises `RefreshReauthenticationRequired` when a DBSC-bound root has no
DBSC cookie, or the stored credential is still present and `expires_at` is due. That rescue clears
the auth cookies and the Rails session and does not call `OpAuthorityStopCommitter.stop_root`. A
presented secret that does not match the digest, a missing credential, refresh reuse, and a DPoP
mismatch still raise `RefreshRefused` and stop the root with cause `risk`.

`transfer_dbsc_authority!` is unchanged. The credential row, including `expires_at`, moves to the
replacement. Rotation does not mint a new cookie lifetime. The existing renewal assertion that the
replacement keeps `expires_at` remains.

The bound-refresh examples now open `GET /oauth/authorize`. That request runs browser refresh from
the rate-limit browser key before it refuses an incomplete authorization. Logout GET only inspects
the refresh cookie and does not run these preconditions, so it cannot show the stop decision.

## Commands

```text
direnv exec . bin/rails test test/controllers/op_browser_session_request_test.rb -n "/bound browser refresh checks/"
direnv exec . bin/rubocop app/controllers/concerns/op_browser_session_request.rb test/controllers/op_browser_session_request_test.rb
```

## Observations

- Bound refresh scenarios: 7 runs, 60 assertions, 0 failures. `current_before_expiry` rotates and
  does not revoke. `current_at_expiry`, `current_after_expiry`, and `missing_cookie` clear the
  refresh cookie, leave the root unrevoked, and do not add `OpAppAuthorityStopParticipant` or
  `OpOrgAuthorityStopParticipant` rows. `previous_secret`, `session_identifier`, and
  `missing_credential` revoke the root.
- RuboCop: 2 files, no offenses.
- The same logout GET examples that expect HTTP 403 were already returning 200 on this HEAD before
  this change, because that action does not run browser refresh. They were not used as the proof of
  this decision.
