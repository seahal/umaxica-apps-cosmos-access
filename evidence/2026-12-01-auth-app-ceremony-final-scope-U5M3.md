# Auth App ceremony regression scope

HEAD: `74fb23889174d30fb4ee2c61249a5975f142b777`.

The workspace contains uncommitted Auth App flow changes and unrelated edits.
The one-worker full Rails run completed with 6232 tests, 92 failures and 23
errors. That run started before the scoped regression corrections.

After the corrections, the focused one-worker Rails run passed 104 tests and
1368 assertions, covering admission, phase binding, OTP, Sign Up state
writers, CSRF, cancellation, history, and method claim races. The separate
App route contract reached its unrelated step-up cancellation assertion and
failed there because that endpoint resolved to the active step-up controller.
The model dependency check passed in the broader tooling run, which still
reported an unrelated filename-role failure.

The full Ruby lint run reported 15 offenses. ERB lint passed across 1028
templates. JavaScript unit tests passed all 63 cases. `git diff --check`
passed. These results do not establish a passing full repository gate.

The current tree preserves the concurrent ADR's direct OIDC handoff on
new-account completion. An existing-account answer alone grants the
registration Sign In page exception. The original request and the
concurrent amendment differ about the new-account completion destination.
