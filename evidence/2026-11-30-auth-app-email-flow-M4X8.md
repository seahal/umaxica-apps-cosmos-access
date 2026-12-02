# Auth App Email Sign In flow implementation checks

HEAD: `74fb23889174d30fb4ee2c61249a5975f142b777`.

The uncommitted scope includes the Admission foreign key and phase columns, entry guards,
Email Sign In phase and cancellation wiring, signed binding codec and Email Sign In diagram.
Other workspace edits were preserved.

- Focused RuboCop passed on the migration, changed Auth controllers, Flow models, codec,
  binding concern, OTP operation and parameter filtering.
- `bundle exec erb_lint --lint-all` passed across 1028 templates.
- `direnv exec . bin/rails test test/controllers/auth/app/base_app_email_sign_ins_controller_test.rb`
  reached PostgreSQL setup but could not connect to the configured Unix socket.
  No HTTP acceptance or migration execution is established by this run.
- `git diff --check` passed.
