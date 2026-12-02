# Chronicle retention and Visa APP logout retry verification

HEAD was `77701492ce349917d961d744925643fc428fc4b0`. Checks used the
working-tree updates to the Chronicle seed, Visa APP logout concern and confirmation form,
and the listed tests. The checkout also held unrelated changes.

- Ran the scoped Chronicle seed twice with `RAILS_ENV=development bin/rails runner`.
  Both required rows were missing before the first run. The second run preserved the same two
  IDs and settings. Both rows have 365-day, nonpermanent retention.
- Ran `StepUpAuditDeliveryJob.perform_now(source_key: "op_app")` through the development Rails
  runner. All 15 OP APP events pending before the run reached delivered status.
- Replayed the scoped Chronicle seed in the test database, then ran
  `PARALLEL_WORKERS=1 bin/rails test test/integration/oidc_logout_unbound_retry_test.rb test/jobs/step_up_audit_delivery_job_test.rb`.
  Nine tests and 66 assertions passed with zero failures and errors.
- Sent a signed-out browser session through the development Rails HTTP stack using the Rails
  runner. The initial GET and valid new-state GET returned 200. An iframe navigation and a stale
  form submitted with its original Rails CSRF field each returned 403. The replacement form
  returned 303 with the replacement state. The probe did not follow the external redirect.
- Attempted `bin/rails test` with the existing current-device logout, logout-enqueue failure,
  existing-session logout, audit-delivery and Chronicle policy tests. Fixture loading reported a
  foreign-key violation on `op_app_grants.device_session_id`. The initial run also lacked the
  test Chronicle policies, which the scoped replay corrected for the passing targeted run.
  The signed-in logout fixture matrix remains unverified. No existing test records were reset.
- Ran `bin/rubocop` on the seven changed Ruby files, `bundle exec erb_lint` on the updated
  confirmation template, and `git diff --check`. All passed.

AC-1 passed locally. AC-2 and AC-3 passed for unbound no-hint logout and rejected navigation
and stale forms. The fixture failure prevents a verdict on the bound sessions and hinted
confirmation matrix. The tracked Visa logout Mermaid diagram had already been deleted in the
working tree. The transition inventory was updated while preserving that deletion.
