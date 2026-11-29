# Rails session cookie lifetime

Base revision `998c197770e28b214a4405704d991c24cad51477`. Verification included the uncommitted
change to `lib/jit_session_cookie_config.rb`.

- A standalone Ruby check loaded the shared cookie configuration. Production, development, and test
  each returned an expiry of 1,860 seconds with HttpOnly, SameSite=Lax, and no Domain.
- `bin/rubocop lib/jit_session_cookie_config.rb` and `git diff --check` passed.
- `bin/rails test test/unit/jit/session_cookie_config_test.rb` stopped during boot because
  `PUBLIC_AUTH_SERVICE_URL` was absent. No assertions ran.
- Production was not deployed. The repository did not identify a production release target or
  procedure. The local branch contains 378 commits beyond the available `origin/main` reference.
