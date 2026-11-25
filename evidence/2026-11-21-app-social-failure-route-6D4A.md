# App social failure route removal

Base revision: `67078de18`.

App Google and Apple middleware share `RegistrationPhases#fail!`, which clears the stored provider
context and returns a plain-text error locally. The App provider paths have no caller for
`/social/failure`.

- `bin/rails test test/lib/base_app_google_registration_oauth_test.rb` passed with 3 tests and 25
  assertions. The test sends provider error and user cancellation responses through the Google
  middleware with an admitted ceremony and fixture OAuth state.
- Chromium on the development host returned 404 at the retired route and 400 plain text for a Google
  cancellation callback without an admitted ceremony, at 390, 768 and 1440 pixels. An actual
  provider account was not used for this browser check.
