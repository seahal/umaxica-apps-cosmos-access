# Visa DBSC registration and stale-session termination

HEAD was `77701492ce349917d961d744925643fc428fc4b0` on the `hotfix` working tree.
Checks included the existing uncommitted Chromium bare-header support. No DBSC schema change
was required. The uncommitted logout and authorization-controller changes were outside this work.

Relevant changes:

- `app/controllers/concerns/op_browser_session_request.rb` issues a locator and random
  registration nonce, persists the digest and uses the browser credential reader for the DBSC
  cookie. Its other working-tree changes preceded this task.
- `app/controllers/concerns/sign_dbsc_registration_endpoint.rb`,
  `app/lib/dbsc_proof_verifier.rb` and `app/services/dbsc_registration_service.rb`
  implement shared App and Org registration checks, refresh termination and refusal logging.
- `test/controllers/dbsc_controller_test.rb`,
  `test/controllers/op_browser_session_request_test.rb`,
  `test/controllers/visa/app/oidc/results_controller_test.rb`,
  `test/controllers/visa/app/sign/in/resolutions_controller_test.rb`,
  `test/integration/visa_roots_test.rb`, `test/services/dbsc/registration_service_test.rb`
  and `test/support/dbsc_registration_challenge_helper.rb` exercise the digest storage and wire
  behavior. Rails integration tests explicitly omit root cookies where required.
- `docs/architecture/dbsc.md`, `docs/checklists/session-management.md`,
  `docs/mermaid/idp-state-machine-transition-inventory.md` and
  `docs/backlog/2026-12-01-visa-dbsc-registration-missing-after-cross-site-sign-in.md`
  record the protocol and owner checks. Both realm DBSC Mermaid diagrams were already
  deleted in the working tree. Their inventory was updated while preserving those deletions.

## Automated verification

- `direnv exec . env PARALLEL_WORKERS=1 bin/rails test test/integration/visa_roots_test.rb test/services/dbsc/proof_input_validation_test.rb test/services/dbsc/header_parser_test.rb test/serializers/dbsc_header_serializer_test.rb test/security/invariants/visa_dbsc_availability_invariant_test.rb`
  passed with 33 tests and 449 assertions. This exercised both realms and covered a registration
  offer with only a stored digest, registration with and without cookies, cross-site POST refusal,
  reuse, expiry, inactive roots, conflicts, a stale session on a bound or unbound root, and
  renewal with a challenge followed by the signed proof.
- The same serial command with `test/controllers/dbsc_controller_test.rb`,
  `test/controllers/op_browser_session_request_test.rb`,
  `test/controllers/concerns/dbsc_registration_endpoint_wiring_test.rb`,
  `test/controllers/concerns/dbsc_request_logging_test.rb`,
  `test/services/dbsc/registration_service_test.rb`, `test/services/dbsc/verification_service_test.rb`,
  `test/lib/dbsc_proof_verifier_test.rb`, `test/concurrency/visa_dbsc_renewal_replay_test.rb`
  and the two changed sign-in controller tests ran 87 tests with zero assertion failures and
  85 fixture-load errors. The observed constraint was `fk_rails_7ed14683a0` on
  `client_token_dbsc_challenges`. An earlier run also hit
  `fk_op_app_grants_on_device_session_id`. No fixture repair was made.
- `direnv exec . bin/rails test test/controllers/dbsc_header_boundary_test.rb` failed to load
  before the task changes with the already reported `observability_redactor` LoadError.
- `direnv exec . bin/rubocop` passed on all 11 changed Ruby files listed above.
  `git diff --check` passed.

## Owner Chromium verification

Pending. Follow the [owner verification steps](../docs/backlog/2026-12-01-visa-dbsc-registration-missing-after-cross-site-sign-in.md#owner-chromium-verification)
and record the build and observed statuses without proof, challenge, cookie or session values.

| Case | Registration | Renewal or termination |
| --- | --- | --- |
| Base App via Google | Pending | Pending |
| Base App via email | Pending | Pending |
| Stale browser DBSC session | Prior successful registration required | Pending |
