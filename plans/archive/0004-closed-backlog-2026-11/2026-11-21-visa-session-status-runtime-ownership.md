# Assign Visa session status to its realm runtime role

Archive note: closed and archived on 2026-11-23 (implemented and verified in dedicated local processes; cross-repo browser logout check remains in `docs/backlog/2026-11-21-base-org-logout-browser-recheck.md`).

Status: Implemented and verified in dedicated local Rails processes.
Cross-repository browser logout remains in its browser recheck backlog.

The former App and Org routes for `POST /oidc/session_status` both dispatched to
`visa/session_statuses#create`. The request's realm comes from route defaults,
but the runtime role guard makes its decision from the controller path before
any action callbacks. `RuntimeRole.route_owner` requires an App or Org segment
in Visa controller paths. The shared process serves the route, while a dedicated
OP process returns 404 before client assertion validation. The Access CI
runtime ownership test listed this controller as unowned.

Base still uses this endpoint for logout outcome checks. Current App and Org
protected requests use OAuth refresh at the session deadline through
`BaseRpSessionRefreshOperation`. A shared-runtime test pass leaves the
logout outcome lookup under independently deployed OP roles unverified.

Access now routes the endpoint to a realm-qualified controller with a fixed realm in each
OP cell, sharing the existing implementation. The public URL, assertion
checks and response contract are retained. Verify App and Org independently in their
dedicated OP roles and verify that the opposite OP role, Auth roles and RP roles
all refuse before database access. Verify logout outcome checks for both Base clients. Step-up has its own
ownership failures and is outside this item.


Governance `ac81f1e4a7737c57cf7e08437c03f5da283d5caf` passed 27 tests and 381
assertions on its test databases with unrelated worktree changes. The run
covered the App and Org refresh deadlines, revocation ordering and App
callback races. Visa responses used test substitutes. No dedicated OP
process or browser logout was exercised by that run.

Access `863dac83f4b8ca6af817737998ef55fff3b0acd8` passed the signed
logout status request for both owning roles in the integration suite
(62 tests, 826 assertions). The role was simulated inside the test process.
The full route ownership test on the active worktree had one failure and
one error, both reporting the unrelated unowned Step-Up completion routes.
It no longer listed either session-status controller.

At Access `3cdc1f8cd877f687c7bd6cc5a97b7491f975a06b`, separate
`direnv exec . env RAILS_ENV=test UMAXICA_RUNTIME_ROLE=<role> bin/rails runner`
processes booted with `op-base-app` and `op-base-org`. With the test-only
in-memory FQDN flags enabled, an unsigned request to the owning realm
returned 401 and the opposite realm returned 404 in each process. A request
signed with local test configuration returned 200, an inactive session
and an unknown logout outcome for a synthetic reference in each owning
realm. The smoke test used the Rails request stack without an HTTP listener
or a running Governance process. Browser logout and deployed acceptance
remain separate checks.

## Cross-repository signing check

Governance `42c94f325c5187ee5a94dcd617b883ba8d249693` generated assertions
under its test configuration. Access
`f0b4bb9f31a81bb20c9a01ec723d212f1f4ed0b5` verified them through independent
OP Rails runtimes and the actual status route. Issuer configuration matched in
both realms. Org returned 200 and the expected inactive, unknown result. App
returned 401. A separate check confirmed that Access's App test client
namespace had no public key for the signing key ID in the Governance assertion.
This is a cross-repository test key registration gap. The previous local
Access signer smoke test does not cover it. No credentials were changed.

A follow-up App probe generated a new Governance test assertion and issued it
to the Access test request stack. It returned 401 with the default registry.
Adding only the matching public JWK to the test process's in-memory
`OIDC_CLIENT_BASE_RP_APP_WW_PUBLIC_KEYSET` environment and reloading the
registry changed the same request to 200. Existing keys were retained and the
registry's global key ID validation passed. This isolates the failure to
test key registration. The override ended with the process. Persistent
credentials and deployment configuration were outside the probe.
