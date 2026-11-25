# Auth App passkey history guard and CSRF verification

Base HEAD: `a78de49b62ce2327765fdacb59208c3efc4cbee7`. Verification used the dirty working tree,
including the untracked Auth history guard module, Auth partial, request security concern, and
system test.

- The development Puma process returned 404 for the resolved guard URL before restart. A fresh
  Rails process resolved `auth/history_guard.js` through Propshaft's dynamic resolver. After
  restarting the development server, the same URL returned HTTP 200 with `text/javascript` and
  bytes matching the working-tree module.
- The first Chromium run exposed a missing `reference` local in the Auth-only partial. Auth uses
  a snapshot without an explicit reference, so the partial now omits that optional data attribute.
- `bin/rails test:system test/system/auth/ceremony_deadline_test.rb:8` passed with 1 run and 24
  assertions. Chromium reached the App passkey screen, fetched the history guard with HTTP 200,
  received HTTP 422 when posting options without a CSRF token, and received the existing HTTP 410
  response when posting with a valid token after the ceremony deadline.
- Targeted RuboCop and ERB lint passed. The worktree-wide whitespace check reported a pre-existing
  blank line at EOF in `adr/cosmos-identity-without-inertia.md`.

The browser check used isolated test data. It did not complete a WebAuthn sign-in or exercise a
deployment.
