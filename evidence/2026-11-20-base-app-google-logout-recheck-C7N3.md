# Base App Google sign-in and Visa logout recheck

- Access HEAD `ce012842435eb196ebf03ab7ee0ef6d50daed8e2`.
- Governance HEAD `c1b771c62047458bd28237c59c89b93e59425d2d`.
- Both development worktrees contained uncommitted changes. The logout handler, Jump return verifier
  and Access logout integration test matched HEAD during this check.

The owner signed in through Google in the development browser. Access recorded Google callback
`303`, Visa result `303`, token exchange `200` following the DPoP nonce round trip, and session
status `200`. Governance recorded the Base callback `303` and dashboard `200`.

The first logout launch reproduced the Visa entry issue. Base `POST /sign/out` returned `303`.
Visa's Jump return and region normalization gave `303` and `302`, then the first canonical
`GET /oidc/logout` returned `403`. A later entry returned `200`. Visa's confirmation POST returned
`303` without the previous N+1 exception. The stop yielded one acknowledged delivery event,
Governance's `POST /oidc/closures` returned `200`, and Base's completion ended in `200`.

A loopback Chromium 1254 Playwright probe with synthetic HTTPS hosts and a Strict cookie preserved
the cookie across a Base-initiated POST, an external Jump redirect, Visa's return-token stripping
redirect and region normalization. Starting the navigation from a cross-site document instead
withheld the cookie at the canonical GET. A user POST from that Visa page then sent the cookie. The
live request's cookie exclusion reason remains unverified.

Access command
`direnv exec . env RAILS_ENV=test PARALLEL_WORKERS=1 bin/rails test test/integration/oidc_current_device_logout_test.rb`
yielded 62 runs, 818 assertions, zero failures, zero errors, and zero skips across App and Org. The
first-hop browser issue remains open. This run verified the App browser confirmation and completion
sequence.
