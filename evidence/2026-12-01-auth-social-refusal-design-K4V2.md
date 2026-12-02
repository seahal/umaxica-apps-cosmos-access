# Auth social sign-in refusal presentation

HEAD: `74fb23889174d30fb4ee2c61249a5975f142b777`.

Verified in a working tree with pre-existing Auth changes, including the shared Google/Apple
callback controller and its not-found view. This change updates only the shared view, English and
Japanese copy, and presentation assertions in the existing callback test. Refusal logic, response
status, headers, and the recovery destination are unchanged.

- `direnv exec . bundle exec erb_lint app/views/auth/app/base_app_google_callbacks/not_found.html.erb` passed.
- Ruby syntax check for the callback test passed. Both locale bundles parsed and contained all
  three nonempty message values. `git diff --check` passed.
- `direnv exec . bin/rails test test/controllers/auth/app/base_app_google_callbacks_controller_test.rb`
  stopped at the local PostgreSQL connection before running assertions. The rendered browser page
  and recovery navigation were not exercised.
