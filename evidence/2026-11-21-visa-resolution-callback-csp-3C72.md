# Visa App resolution callback CSP

The session-limit form POST returned 303. The resolution controller uses the authorization
transaction's registered callback on Base App at `/oidc/callback`. Governance recorded no callback
for the observed attempt. Visa received an enforced `form-action` CSP violation for the resolution
document. The document allowed only same-origin form navigation.

The updated resolution page also permits the validated callback source, without query values. The
Rails controller suite passed 5 tests and 24 assertions. In an isolated Chromium test with
JavaScript disabled, both forms reached the POST handler and returned 303. Only the policy including
the callback allowed the browser to reach the callback server.

A later attempt in the original browser stopped earlier at Visa admission confirmation with 503. The
existing-root branch calls `admission_root_actor`, which raises `GovernanceLookupUnavailableError`
for Visa roots. This code remains fail-closed.
