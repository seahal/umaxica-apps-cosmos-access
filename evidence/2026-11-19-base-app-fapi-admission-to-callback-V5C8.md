# Base App FAPI admission through callback redirect

Baseline: Access `9ee50a29c`, Governance `9d1978e04`.

A Rails integration test follows authenticated PAR, Visa's cookie bootstrap, Auth admission, Visa
browser confirmation, and Auth admission redemption. It exposed a strict-loading error in Visa
confirmation. That action now uses the authorization transaction already locked by the admission
coordinator. Auth's entry-reference lookup preloads the authorization transaction for readers.

The test records the passkey evidence fields normally written by H4 after admission, then follows
the actual Auth handoff and Visa result GET. Visa issues a code and redirects to the registered
Base callback with state and issuer. This test stops at the callback redirect. The existing
regional canonicalization returns 302 before Visa checks the confirmation binding.

- Access PAR, authorization result finalizer, admission coordinator contract, and signed
  registration answer tests: 31 tests, 244 assertions, no failures or errors.
- Governance FAPI browser entry, finalizer and exchange tests: 12 tests, 107 assertions, no failures
  or errors. These exercise the registered callback and RP session with a test token exchange.
- An additional Governance run including the legacy callback suite reported eight errors in 15
  tests. A reproduced error occurs in its stub host configuration, which lacks `auth_service`.
  That suite still defines front-channel ID token cases.

Live SES delivery, browser enrollment and the subsequent callback across the real services remain
unverified.
