# Run the real Turnstile verifier in tests; stub only the siteverify HTTP call

Status: Open, under consideration by the owner (2026-11-25). Owner: Access.

## Observation

The test suite replaces the whole Turnstile verifier. `test/test_helper.rb` sets
`config.x.turnstile.verifier` to `TurnstileVerifierStub`
(`test/support/turnstile_verifier_stub.rb`), overriding `config/initializers/turnstile.rb`.
Controller tests then stub `verify_for_ceremony` to return `{ "success" => true }`. The `hostname`,
`action` and `cdata` matching in `JitSecurityTurnstileVerifier` therefore never runs in controller
or integration tests. Only `test/unit/jit/security/turnstile_verifier_test.rb` exercises it.

A controller that passes a wrong `expected_action`, `expected_hostname` or `expected_cdata` still
passes its tests and fails only in a running environment. The stub is used in 8 test files with 35
references (counted 2026-11-25).

Related check on 2026-11-25: with Cloudflare's always-pass test keys (`1x00000000000000000000AA` /
`1x0000000000000000000000000000000AA`), siteverify returns `success: true`,
`hostname: "example.com"` and no `action` or `cdata`. The real verifier correctly refuses that
result, so test keys alone cannot make tests or development sign-in pass, and calling Cloudflare
from tests would add a network dependency.

## Proposed direction

1. Tests use the same verifier class as development and production; remove the
   `config.x.turnstile.verifier` override from `test/test_helper.rb`.
2. Replace only the outbound siteverify HTTP call, through the existing outbound HTTP test double
   (`test/support/outbound_http_stub.rb`). The stubbed response has the shape of a real siteverify
   answer and carries the `hostname`, `action` and `cdata` the page under test expects. No test
   reaches the network.
3. Configure the test environment with Cloudflare's published test keys, so real keys never enter
   the test environment.
4. Cover the refusal cases through the same path: `success: false`, mismatched hostname, action or
   cdata, and siteverify unavailable.
5. Once no test needs it, remove `TurnstileVerifierStub` and, if nothing else uses it, the
   `config.x.turnstile.verifier` / `Turnstile::VerifierFactory` injection point, so no configuration
   can swap out verification.

## Open questions

- Whether to keep the injection point at all (removing it also removes any way to bypass Turnstile
  through configuration).
- Whether the shared test helper for building a siteverify response belongs in `test/support/`
  alongside `OutboundHttpStub`.

## Acceptance

- `bin/rails test` passes with `JitSecurityTurnstileVerifier` in every Turnstile-protected flow
  (email, telephone and Google registration; email and secret sign-in).
- A test that passes a wrong expected action, hostname or cdata fails.
- No test opens a connection to `challenges.cloudflare.com`.
