# Telephone OTP cancellation through Visa

- Access HEAD: `77701492ce349917d961d744925643fc428fc4b0`.
- Cockpit HEAD: `987bf8f96c19e28f57c9b928bad0dc4e503b77a0`.
- Used the local working trees and the dedicated Chromium registration runner.
  Restarted the existing local PostgreSQL and Valkey containers to run it.
- `bash scripts/registration-e2e/run.sh ../umaxica-apps-cosmos-cockpit telephone cancel`
  reproduced the prior HTTP 422 on Back. After the controller change, it
  reached Visa cancellation and the RP callback with `access_denied`.
  The RP interruption page returned HTTP 200.
- Chromium Back and direct navigation to the same old signed OTP URL both
  returned HTTP 410 without an OTP form. The sign-up entry also returned
  410. The Auth locator was removed, and the OTP, Flow, Auth ceremony, and
  parent OIDC authorization were canceled with no issued session reference.
- The cancellation scenario used the existing browser restrictions and left
  Chromium's Back/Forward Cache available.
- Scoped RuboCop, Ruby, Node and Bash syntax checks, and `git diff --check` passed.
- `bin/rails test test/controllers/auth/app/base_app_telephone_registrations_controller_test.rb test/controllers/auth/app/sign_cancellations_controller_test.rb` passed with 12 tests and 109 assertions.
- The Email cancellation scenario also passed on retry against Jump HEAD
  `ba58523f7ac80acbeb9cbcfc6a8ed3e9a1f66de5`, including both HTTP 410 checks.
