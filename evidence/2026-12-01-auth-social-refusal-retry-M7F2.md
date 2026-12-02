# Auth social refusal and retry verification

HEAD: `74fb23889174d30fb4ee2c61249a5975f142b777`.

Verified with the existing uncommitted shared callback, refusal view, locale strings, and focused
callback tests. Added a regression assertion that follows the rendered link through the Rails
router using the same admitted test browser state. Production code was not changed in this pass.

- `pg_isready -h "$PWD/tmp/sock/pg"` accepted connections outside the sandbox, and Podman reported
  the existing Access PostgreSQL container healthy. No service restart, database reset or database
  configuration change was needed.
- `direnv exec . env PARALLEL_WORKERS=1 bin/rails test test/controllers/auth/app/base_app_google_callbacks_controller_test.rb`
  passed with 10 runs, 108 assertions, no failures or errors. Both simulated provider callbacks
  returned the HTML refusal with HTTP 404 and recorded no authentication evidence. Following the
  link returned HTTP 200 and displayed the sign-in method chooser with the passkey option.
- A disposable Playwright probe replayed the actual Rails HTML responses and their relevant
  security headers in Chromium. For both providers, at 390 px and 1280 px, the heading and
  primary action were visible and the action was at least 48 px tall. Clicking at the narrower
  width and pressing Enter at the wider width both navigated to the sign-in method chooser.
  The combined probe passed with 10 runs, 136 assertions, no failures or errors. It did not call
  Google, Apple, or Governance.
- Focused RuboCop and `git diff --check` passed.
