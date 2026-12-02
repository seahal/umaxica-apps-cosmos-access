# Governance registration epoch and Access issuance boundary

Access HEAD: `74fb23889174d30fb4ee2c61249a5975f142b777`.
Cockpit HEAD: `966f5044adcab0a4f0080789752f9a8315074938`.

The uncommitted Cockpit change signs the account-creation epoch as `aep` in
completed Email and Apple H2 answers, alongside the existing Google field,
and as `authentication_epoch` in completed Telephone credential responses.
Initial epoch comes from Governance's registration account creator, not
from the client's later current epoch. Failed responses and registration
start response shapes are unchanged.

- Cockpit: the signed authentication proofs controller and Email H3 ingress
  suites passed 25 tests and 293 assertions. These exercise the actual signed
  Telephone credential completion and Email/Google H2 responses. Six scoped
  Ruby files passed RuboCop.
- Access: after replaying reference seeds in the test environment, the Email
  and Apple signed registration answers, Telephone Passkey registration, and
  Visa authorization result finalizer suites passed 66 tests and 793 assertions.
  The finalizer tests exercise persisted root and authorization code issuance.
- `git diff --check` passed in both repositories.

These are local producer, consumer, and issuance tests at separate
boundaries. They do not establish a single browser transaction traversing
both services. The existing browser test harness denies actual outbound
Governance HTTP and blocks navigation to origins outside its Auth loopback
allowlist, so it cannot serve as that end-to-end proof as configured.
