# App authentication method regression checks

Access HEAD `df931ce8bf058b7d0e1fc1e31f8dabbf8d356e7d`. The tests ran against the current working
tree, which also contained unrelated local changes.

Run from Access with the isolated Rails test configuration.

```sh
direnv exec . env RAILS_ENV=test PARALLEL_WORKERS=1 bin/rails test \
  test/controllers/auth/app/base_app_{apple,email,google,telephone}*test.rb \
  test/controllers/auth/app/base_fapi_passkeys_controller_test.rb \
  test/controllers/auth/app/sign/in/secrets_controller_test.rb \
  test/lib/base_app_{apple,google}_registration_oauth_test.rb
```

Result is 34 tests and 325 assertions with zero failures, errors or skips. This covers controller
and middleware regressions for the requested registration and sign-in methods, including simulated
provider and delivery responses. The browser access host was unavailable, so this run does not
verify an external identity provider callback, real delivery or Base session installation in a
browser.
