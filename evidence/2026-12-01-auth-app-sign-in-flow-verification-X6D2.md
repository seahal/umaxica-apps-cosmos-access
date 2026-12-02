# Auth App Sign In flow verification

HEAD: `74fb23889174d30fb4ee2c61249a5975f142b777`.

Tested uncommitted changes to the Auth App Sign In Flow migration, phase guards,
toggle refusal, and Email OTP commit and post-commit queue path. The workspace
contained unrelated modifications.

- The test database applied migrations 20261130011400–20261130011402. The foreign
  key and check constraint were validated separately from their creation, and
  both admission indexes were created concurrently.
- `direnv exec . bin/rails test test/controllers/auth/app/base_app_email_sign_ins_controller_test.rb test/controllers/auth/app/sign/toggles_controller_test.rb`
  passed with 15 tests and 246 assertions using the local test PostgreSQL socket.
- JavaScript unit tests passed (62 tests) before the Passkey cancellation form
  follow-up. ERB lint passed before that same follow-up.
- `git diff --check` passed. Full Rails verification and coverage of cancellation,
  registration phases, and Passkey browser transport remain open.
