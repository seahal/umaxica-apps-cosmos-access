# Verify Visa UserInfo interoperability

Status: External RP and staging verification pending. App and Org.

Visa returns JSON containing the authenticated `sub` after validating the DPoP
proof and checking the active OAuth grant on the writer. It rejects stopped grants
and does not return profile claims. Discovery lists the claims currently issued.
Implementation: `2c6408b76`. Refresh-to-UserInfo regression: `7dd0a01b4`.

Local acceptance checks on the Access worktree at `7dd0a01b4`, which contained
unrelated changes:

- The App session-resolution test exchanged the authorization code at the token
  endpoint and used the returned access token at UserInfo. The request returned
  200 and its subject exactly matched the ID token subject. 1 test, 36 assertions.
- The Org code-redemption test passed the access token from the redemption service
  through the real HTTP UserInfo route. It returned 200 with the same subject as
  the ID token. 1 test, 68 assertions.
- Both code-to-UserInfo checks used temporary assertions in existing tests to
  preserve staged and unstaged work. The committed refresh regression exercises
  UserInfo before and after root stop for both realms.

Confirm code exchange and the UserInfo subject comparison with the external reference
RP when that trial resumes. Do not use real profile data in the verification record.
