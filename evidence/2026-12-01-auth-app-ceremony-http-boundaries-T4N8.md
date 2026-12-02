# Auth App ceremony HTTP boundaries

HEAD: `74fb23889174d30fb4ee2c61249a5975f142b777`.

The workspace contained uncommitted Auth App method Flow, history fingerprint, and
Telephone passkey changes, plus unrelated edits.

- The combined focused Rails run covered 40 tests and 662 assertions, with no
  failures or errors. It included the Email and Telephone entry refusal matrix,
  old signed step reads and writes, expired Email Sign In Flow, Auth cancellations,
  signed Email completion, Telephone birthdate and passkey, and Email OTP races.
- The Email Sign In integration test followed the Auth cancellation handoff to
  Visa and asserted the registered RP callback location, the original OIDC state,
  `access_denied`, and no authorization code. The Base nonce used the existing
  fixture.
- Focused Ruby lint and `git diff --check` passed. The older full-suite run is
  recorded in the preceding regression evidence. A same-Admission simultaneous
  method-start test and a green full Rails suite are not established here.
