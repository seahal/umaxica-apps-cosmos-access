# Base App contact and social link plan verification

Access HEAD `74fb23889174d30fb4ee2c61249a5975f142b777`. Cockpit read-only reference HEAD
`987bf8f96c19e28f57c9b928bad0dc4e503b77a0`. Access already contained substantial unrelated tracked
and untracked changes, including Auth routes, telephone signup, and registration E2E scripts. This
item adds only the plan and this evidence.

- Checkout comparison located the two named commits, prior evidence, ticket and PasskeyShow in
  Cockpit, not Access. Cockpit's contact proposal contains the supersession. Access's copy does not.
  Checked Cockpit routes, permissions, Inertia props and handoff controllers against Access routes,
  settings OAuth middleware, and candidate operation. No other repository was modified.
- Reviewed all four acceptance items, their checklist references, and the distinction between
  implemented pieces and proposals. `git diff --no-index --check /dev/null <file>` on each new file
  produced no whitespace diagnostics.
- `bin/rails test test/controllers/auth/app/social/link_handoffs_controller_test.rb test/integration/settings_social_link_browser_test.rb test/controllers/auth/app/base_app_telephone_registrations_controller_test.rb`
  initially stopped at missing host configuration. Retrying with the checkout environment and
  `RAILS_ENV=test` reached PostgreSQL but could not connect to the configured test socket. No
  assertions ran. The prior 232-test run is from Cockpit and was not repeated.
- `bun run check` in Access passed formatting, then stopped on existing lint errors in
  `scripts/registration-e2e/{gateway,browser}.mjs`. No downstream typecheck ran.
- `bin/rubocop` in Access inspected 2,215 files and found 26 offenses outside this docs-only item.
- `bundle exec erb_lint --lint-all` in Access passed on 1,028 files.
