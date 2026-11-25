# OpenID Conformance Suite run against Visa App (development)

- Date: 2026-11-25
- HEAD: `a78de49b62ce2327765fdacb59208c3efc4cbee7`
- Uncommitted changes affected results: yes. The tested server runs from the working tree, which
  includes uncommitted RS256 ID Token support, two FAPI PAR migrations (split for strong_migrations),
  the development-only conformance client registration
  (`OidcClientStoresStaticClientStore.conformance_suite_clients`, ADR
  `adr/oidc-rp-scope-umaxica-tlds-only.md` decision 6) and a development RS256 key in
  `config/credentials/development.yml.enc`.
- Target: `https://visa.umaxica.app` (local puma behind a Cloudflare tunnel, Rails development mode).
- Suite: hosted `https://www.certification.openid.net`, suite version 5.3.5, results unpublished.
- Pacing: one module at a time. About one minute between modules up to FAPI 2.0 module 18; the owner then waived the wait, and later modules ran back to back, still one at a time.
- Sign-in steps in the browser are performed by the owner; everything else by the agent.

## Results

| # | Plan | Module | Result | Log | Notes |
|---|---|---|---|---|---|
| 1 | Config OP (q36o8kZ2q9eqb) | oidcc-discovery-endpoint-verification | PASSED | imkcAzuAGlBCDwc | 36 success |
| 2 | FAPI2 SP Final (N5aFPyw8wErE8) | fapi2-security-profile-final-discovery-end-point-verification | PASSED | 3WVEHqwoCFQ9AwN | 27 success |
| 3 | RP-Initiated Logout (95W8V8bX8LNek) | oidcc-rp-initiated-logout-discovery-endpoint-verification | PASSED (earlier plan mn80SrfNzNRV4) | 2lsAi7LdEv4Fucm | 9 success |
| 4 | RP-Initiated Logout (95W8V8bX8LNek) | oidcc-rp-initiated-logout | FAILED (interrupted) | UknyuZ79OjYGezL | F1, F2 |
| 5 | RP-Initiated Logout (95W8V8bX8LNek) | oidcc-rp-initiated-logout-bad-post-logout-redirect-uri | FAILED (interrupted) | Lfy0UkW49zZXvC8 | F1, F2 |
| 6 | RP-Initiated Logout (95W8V8bX8LNek) | oidcc-rp-initiated-logout-modified-id-token-hint | FAILED (interrupted) | u2yZTnTD0wlx02R | F1, F2 |
| 7 | RP-Initiated Logout (95W8V8bX8LNek) | oidcc-rp-initiated-logout-no-id-token-hint | FAILED (interrupted) | kvm74ETzpDElRYn | F1, F2 |
| 8 | RP-Initiated Logout (95W8V8bX8LNek) | oidcc-rp-initiated-logout-no-params | FAILED (interrupted) | YBpwDwd8TViuGwJ | F1, F2 |
| 9 | RP-Initiated Logout (95W8V8bX8LNek) | oidcc-rp-initiated-logout-no-post-logout-redirect-uri | FAILED (interrupted) | YybfdlbwB6FV6D2 | F1, F2 |
| 10 | RP-Initiated Logout (95W8V8bX8LNek) | oidcc-rp-initiated-logout-no-state | FAILED (interrupted) | bQPECzlP0AIxtkL | F1, F2 |
| 11 | RP-Initiated Logout (95W8V8bX8LNek) | oidcc-rp-initiated-logout-only-state | FAILED (interrupted) | MZvu4EjcgSzIQd9 | F1, F2 |
| 12 | RP-Initiated Logout (95W8V8bX8LNek) | oidcc-rp-initiated-logout-query-added-to-post-logout-redirect-uri | FAILED (interrupted) | NRglh5uYOLN5Su2 | F1, F2 |
| 13 | RP-Initiated Logout (95W8V8bX8LNek) | oidcc-rp-initiated-logout-bad-id-token-hint | FAILED (interrupted at setup) | 7YoUh1JjmzPPtn7 | F2, F3 |
| 14 | Back-Channel Logout (QVLSVQlXhRCUj) | oidcc-backchannel-logout-discovery-endpoint-verification | PASSED | VFVbsYsxTga2pqS | 11 success |
| 15 | Back-Channel Logout (QVLSVQlXhRCUj) | oidcc-backchannel-rp-initiated-logout | FAILED (interrupted) | P6nraAxEpdyUZnL | F1, F2 |
| 16 | FAPI2 SP Final (5o1eJAUG8qbaV) | fapi2-security-profile-final-discovery-end-point-verification | PASSED | mCZORLsy7tpJKNm | 27 success; plan with conformance clients |
| 17 | FAPI2 SP Final (5o1eJAUG8qbaV) | fapi2-security-profile-final-happy-flow | INTERRUPTED (46 success, 0 failure before stop) | jrd42atN5Jd9Ghf | PAR with private_key_jwt and DPoP succeeded (201); authorize refused, F4 |
| 18 | FAPI2 SP Final (5o1eJAUG8qbaV) | user-rejects-authentication | INTERRUPTED | gzfq8Y8XfB6m7Bx | PAR ok; authorize 400, F4 |
| 19 | FAPI2 SP Final (5o1eJAUG8qbaV) | ensure-authorization-request-without-state-success | INTERRUPTED | qopvgtj809yaFbd | PAR ok; authorize 400, F4 |
| 20 | FAPI2 SP Final (5o1eJAUG8qbaV) | ensure-authorization-request-without-nonce-success | INTERRUPTED | tG3Ldhp6MBF1x9v | PAR ok; authorize 400, F4 |
| 21 | FAPI2 SP Final (5o1eJAUG8qbaV) | ensure-authorization-request-with-64-char-nonce-success | INTERRUPTED | oaOUdNFg0RkdlhJ | PAR ok; authorize 400, F4 |
| 22 | FAPI2 SP Final (5o1eJAUG8qbaV) | ensure-other-scope-order-succeeds | INTERRUPTED | iCDVXnh6BKVUyv3 | PAR ok; authorize 400, F4 |
| 23 | FAPI2 SP Final (5o1eJAUG8qbaV) | test-claims-parameter-identity-claims | SKIPPED (permitted) | OuqZ7H01AyFR7Ss | claims_parameter_supported absent; suite skips by design |
| 24 | FAPI2 SP Final (5o1eJAUG8qbaV) | access-token-type-header-case-sensitivity | INTERRUPTED | Cf6dSru6WtPWp1Z | PAR ok; authorize 400, F4 |
| 25 | FAPI2 SP Final (5o1eJAUG8qbaV) | check-dpop-proof-nbf-exp | INTERRUPTED | VJyLcMqtrzMUwxT | PAR ok; authorize 400, F4 |
| 26 | FAPI2 SP Final (5o1eJAUG8qbaV) | ensure-dpopproof-with-iat-10seconds-before-succeeds | INTERRUPTED | RJYKPjejJ3CtMnA | PAR ok (DPoP iat -10s accepted); authorize 400, F4 |
| 27 | FAPI2 SP Final (5o1eJAUG8qbaV) | ensure-dpopproof-with-iat-10seconds-after-succeeds | INTERRUPTED | 7ovUb1PBLg8D9xE | PAR ok (DPoP iat +10s accepted); authorize 400, F4 |
| 28 | FAPI2 SP Final (5o1eJAUG8qbaV) | ensure-mismatched-dpop-jkt-fails | PASSED | p5d7j0lFEKvtSax | 38 success; PAR rejects mismatched dpop_jkt |
| 29 | FAPI2 SP Final (5o1eJAUG8qbaV) | ensure-token-endpoint-fails-with-mismatched-dpop-proof-jkt | INTERRUPTED | 1a3otFQNHCCj1sj | PAR ok; authorize 400, F4 |
| 30 | FAPI2 SP Final (5o1eJAUG8qbaV) | ensure-token-endpoint-fails-with-mismatched-dpop-jkt | INTERRUPTED | OclKl5RhLIjK9ot | PAR ok; authorize 400, F4 |
| 31 | FAPI2 SP Final (5o1eJAUG8qbaV) | ensure-dpopproof-at-par-endpoint-binding-success | INTERRUPTED | oD38Bl7KbkvN24Q | PAR ok; authorize 400, F4 |
| 32 | FAPI2 SP Final (5o1eJAUG8qbaV) | ensure-dpop-auth-code-binding-success | INTERRUPTED | eQThbaR1TQi7RCC | PAR ok; authorize 400, F4 |
| 33 | FAPI2 SP Final (5o1eJAUG8qbaV) | ensure-different-nonce-inside-and-outside-request-object | INTERRUPTED | QnPdOM0Bdp8saAY | PAR ok; authorize 400, F4 |
| 34 | FAPI2 SP Final (5o1eJAUG8qbaV) | ensure-different-state-inside-and-outside-request-object | INTERRUPTED | idpdIdt3HjrdU6M | PAR ok; authorize 400, F4 |
| 35 | FAPI2 SP Final (5o1eJAUG8qbaV) | ensure-authorization-request-with-long-nonce | INTERRUPTED | kvO1W6F5zanDqQI | PAR ok; authorize 400, F4 |
| 36 | FAPI2 SP Final (5o1eJAUG8qbaV) | ensure-authorization-request-with-long-state | INTERRUPTED | kUfrugYDNcQ85GN | PAR ok; authorize 400, F4 |
| 37 | FAPI2 SP Final (5o1eJAUG8qbaV) | state-only-outside-request-object-not-used | INTERRUPTED | sdS81IH4vY6xhHl | PAR ok; authorize 400, F4 |
| 38 | FAPI2 SP Final (5o1eJAUG8qbaV) | ensure-request-object-without-redirect-uri-fails | PASSED | 9qPG91y9m7LphMr | 32 success; PAR rejects missing redirect_uri |
| 39 | FAPI2 SP Final (5o1eJAUG8qbaV) | plain-fapi-tolerate-unregistered-redirect-uri | PASSED | pPqGJhjklxXb4Xu | 32 success |
| 40 | FAPI2 SP Final (5o1eJAUG8qbaV) | ensure-unsigned-authorization-request-without-using-par-fails | INTERRUPTED (correct refusal; screenshot needed) | JQyn3Dx46ilmXDO | F5 |
| 41 | FAPI2 SP Final (5o1eJAUG8qbaV) | ensure-redirect-uri-in-authorization-request | PASSED | TtrmIS1ewZbeZ94 | 31 success |
| 42 | FAPI2 SP Final (5o1eJAUG8qbaV) | ensure-response-type-code-idtoken-fails | PASSED | oO8XLc0H6krnlWK | 32 success |
| 43 | FAPI2 SP Final (5o1eJAUG8qbaV) | ensure-response-type-token-fails | PASSED | NSS7A4Q4U4s5fOp | 32 success |
| 44 | FAPI2 SP Final (5o1eJAUG8qbaV) | ensure-client-id-in-token-endpoint | INTERRUPTED | 8XnzThj8C0xpswa | PAR ok; authorize 400, F4 |
| 45 | FAPI2 SP Final (5o1eJAUG8qbaV) | ensure-holder-of-key-required | INTERRUPTED | wyitC4eA02QI4pJ | PAR ok; authorize 400, F4 |
| 46 | FAPI2 SP Final (5o1eJAUG8qbaV) | ensure-holder-of-key-required-at-non-alias-token-endpoint | SKIPPED (permitted) | 38Lfp0gS8gMrIJy | no mtls_endpoint_aliases; not applicable |
| 47 | FAPI2 SP Final (5o1eJAUG8qbaV) | ensure-authorization-code-is-bound-to-client | INTERRUPTED | D41MGdbdXK3755s | PAR ok; authorize 400, F4 |
| 48 | FAPI2 SP Final (5o1eJAUG8qbaV) | attempt-reuse-authorization-code-after-one-second | INTERRUPTED | SYLkVN7EBDCfiMi | PAR ok; authorize 400, F4 |
| 49 | FAPI2 SP Final (5o1eJAUG8qbaV) | ensure-token-endpoint-fails-with-expired-auth-code | INTERRUPTED | CYp2DiZI6XRdqnK | PAR ok; authorize 400, F4 |
| 50 | FAPI2 SP Final (5o1eJAUG8qbaV) | ensure-signed-client-assertion-with-RS256-fails | INTERRUPTED | Ko5qXCOFVnxov62 | PAR ok; authorize 400, F4 |
| 51 | FAPI2 SP Final (5o1eJAUG8qbaV) | ensure-client-assertion-in-token-endpoint | INTERRUPTED | vSPi4pAnbVomsSA | PAR ok; authorize 400, F4 |
| 52 | FAPI2 SP Final (5o1eJAUG8qbaV) | ensure-client-assertion-with-exp-is-5-minutes-in-past-fails | INTERRUPTED | ymC9rmeaTvjaajr | PAR ok; authorize 400, F4 |
| 53 | FAPI2 SP Final (5o1eJAUG8qbaV) | ensure-client-assertion-with-wrong-aud-fails | INTERRUPTED | sSJeOXEO4HNoSZn | PAR ok; authorize 400, F4 |
| 54 | FAPI2 SP Final (5o1eJAUG8qbaV) | ensure-client-assertion-with-no-sub-fails | INTERRUPTED | XbzZnL6lF121nep | PAR ok; authorize 400, F4 |
| 55 | FAPI2 SP Final (5o1eJAUG8qbaV) | ensure-invalid-client-assertions-fail | PASSED | 6W7rr2fDePggo1J | 127 success; PAR rejects every invalid client assertion variant |
| 56 | FAPI2 SP Final (5o1eJAUG8qbaV) | dpop-negative-tests | INTERRUPTED | xtpRC3N740etHft | PAR ok; authorize 400, F4 |
| 57 | FAPI2 SP Final (5o1eJAUG8qbaV) | refresh-token | INTERRUPTED | 5MkpN8BBCNpUPbo | PAR ok; authorize 400, F4 |
| 58 | FAPI2 SP Final (5o1eJAUG8qbaV) | par-ensure-reused-request-uri-prior-to-auth-completion-succeeds | INTERRUPTED | uEBB74AlCAxHoeD | PAR ok; authorize 400, F4 |
| 59 | FAPI2 SP Final (5o1eJAUG8qbaV) | par-attempt-reuse-request_uri | INTERRUPTED | FmYJnmT3FNbkuaU | PAR ok; authorize 400, F4 |
| 60 | FAPI2 SP Final (5o1eJAUG8qbaV) | par-attempt-to-use-expired-request_uri | INTERRUPTED (agent stopped it during its expiry wait; rerun below) | hsTywnnhOpmwHAv | agent error, not a Visa result |
| 61 | FAPI2 SP Final (5o1eJAUG8qbaV) | par-attempt-to-use-request_uri-for-different-client | INTERRUPTED | oX0bDW32dXSFi71 | PAR ok; authorize 400, F4 |
| 62 | FAPI2 SP Final (5o1eJAUG8qbaV) | par-attempt-to-use-expired-request_uri (rerun) | INTERRUPTED (refused; screenshot needed) | F5ihk9s7aGD89Ru | waited for expiry; authorize 400, but F4 rejects first, so expiry enforcement is not shown; F4, F5 |
| 63 | FAPI2 SP Final (5o1eJAUG8qbaV) | par-authorization-request-containing-request_uri-form-param | PASSED | biI0sI4zy1NVQzD | 31 success |
| 64 | FAPI2 SP Final (5o1eJAUG8qbaV) | par-attempt-invalid-http-method | PASSED | aQ6Hc1yiX0xqrhl | 30 success |
| 65 | FAPI2 SP Final (5o1eJAUG8qbaV) | par-ensure-pkce-required | PASSED | qmPwSMcyax6dmEM | 30 success |
| 66 | FAPI2 SP Final (5o1eJAUG8qbaV) | ensure-pkce-code-verifier-required | INTERRUPTED | My0aGziwapSTwqC | PAR ok; authorize 400, F4 |
| 67 | FAPI2 SP Final (5o1eJAUG8qbaV) | incorrect-pkce-code-verifier-rejected | INTERRUPTED | ZYFzs30SsbUKeps | PAR ok; authorize 400, F4 |
| 68 | FAPI2 SP Final (5o1eJAUG8qbaV) | par-plain-pkce-rejected | PASSED | UGcA0P545VyeFsv | 32 success; PAR rejects plain PKCE |
| 69 | FAPI2 SP Final (5o1eJAUG8qbaV) | par-without-duplicate-parameters | INTERRUPTED (agent stopped at sign-in page) | BAIpyAE5aCW8OHB | sends only client_id + request_uri, passes F4 and reaches auth.umaxica.app sign-in; rerun with owner sign-in below |
| 70 | FAPI2 SP Final (5o1eJAUG8qbaV) | par-without-duplicate-parameters (rerun with owner) | FAILED at sign-up switch | fJeDbxIihv7QaxT | reached sign-in; email sign-in 422 x5; switch to sign-up gave 400 at /oidc/toggle, F6 |
| 71 | FAPI2 SP Final (5o1eJAUG8qbaV) | ensure-unsigned-authorization-request-without-using-par-fails (rerun, screenshot) | REVIEW (finished) | YkHuQ2viqXj9c61 | authorize without PAR shows inval_request error page; screenshot uploaded; awaits OIDF manual review; F5 resolved |
| 72 | FAPI2 SP Final (5o1eJAUG8qbaV) | par-attempt-to-use-expired-request_uri (rerun after F4 fix, screenshot) | REVIEW (finished) | N4ht0GSDEj3MUqM | after the suite's expiry wait, the matching authorize URL returns 400; F4 no longer applies, so the refusal is the expiry check; screenshot uploaded; F5 resolved |

## Findings

### F1: a non-PAR authorization request is sent to a Jump error page instead of an OAuth error

The OIDC logout plans start with a plain authorization request (no PAR, no DPoP). For the
registered client `oidf-conformance-1` with its exact `redirect_uri`, Visa redirected the browser
to `https://jump.umaxica.net/?rt=...`, which showed "invalid Jump request". No error response
reached the client's `redirect_uri`, so the suite waited until the agent stopped it.

- Expected by design: Visa requires PAR (`require_pushed_authorization_requests: true`), so the
  request itself must be refused.
- Observed deviation: RFC 6749 section 4.1.2.1 returns errors to a valid, registered
  `redirect_uri` once client and redirect URI are verified. Sending the browser to a Jump error page
  leaves the RP without a protocol answer. Whether this is intended (Jump-only error rendering) needs
  an owner decision.
- Consequence for the plan: every RP-Initiated Logout and Back-Channel Logout module begins with
  this request, so those modules cannot pass while PAR is mandatory for all clients.

### F2: the OIDC logout plans assume `client_secret_basic`

Each OIDC logout module records `EnsureServerConfigurationSupportsClientSecretBasic` as a failure:
Visa advertises only `private_key_jwt` in `token_endpoint_auth_methods_supported`. These plans have
no variant for `private_key_jwt`, so they cannot pass against an OP that refuses shared-secret
client authentication. Supporting `client_secret_basic` would weaken the FAPI client-authentication
policy and is not done without an owner decision.

### F3: `bad-id-token-hint` needs a client secret to forge its test token

`oidcc-rp-initiated-logout-bad-id-token-hint` failed at setup with `GenerateJWKsFromClientSecret`:
the module derives a signing key from `client_secret` to build an invalid `id_token_hint`. The
conformance client has no secret (private_key_jwt only), so the module stops before contacting
Visa. This is the same root cause as F2.

## Status after the logout plans

- Run so far: 15 of 67 modules (Config OP 1, FAPI2 discovery 1, RP-Initiated Logout 11, Back-Channel
  Logout 2). Passed: 4 discovery modules. Failed: 11 logout flow modules, all for F1/F2/F3.
- Pending: 52 FAPI2 Security Profile Final modules. They need the suite plan configuration with the
  two conformance clients' private JWKS, which the owner pastes into the suite
  (`tmp/oidf-conformance-fapi2-config.json`, git-ignored, never committed), and owner sign-in at
  Visa during each flow.

## Key handling note

The FAPI 2.0 configuration hands the two conformance clients' private keys to the hosted suite.
They are treated as disclosed; rotation is tracked in
`plans/2026-11-25-oidf-conformance-client-key-rotation-backlog.md` (not before 2027-01-01, earlier
on publication, pause or suspected exposure).

### F4: the authorization endpoint refuses extra query parameters after PAR

`fapi2-security-profile-final-happy-flow` (OpenID Connect variant) completed PAR successfully:
client authentication with `private_key_jwt`, DPoP, and a `201` response with `request_uri`. The
suite then sent the browser to
`/oauth/authorize?client_id=…&redirect_uri=…&request_uri=…&response_type=code&scope=openid%20profile%20email`.
Visa answered `400` with the plain-text message "認証要求を確認できません。ログインを最初からやり直してください".

Cause: `BasePushedAuthorizationNavigation#par_navigation?`
(`app/controllers/concerns/base_pushed_authorization_navigation.rb`) accepts the request only when
the query parameter names are exactly `client_id` and `request_uri`.

- OpenID Connect Core 1.0 section 6.2 (with RFC 9101 section 6.3) expects `response_type` and
  `scope` as query parameters even when the request is passed by reference, so OpenID Connect RPs,
  including the suite, send them alongside `request_uri`.
- RFC 9126 section 4 lets the authorization server ignore parameters outside the pushed request;
  refusing them is stricter than required.
- Consequence: every FAPI 2.0 flow module stops at this step, before sign-in. The remaining modules
  were not run, because they would repeat this failure; see the status section.

Fixing it changes a security-relevant request filter and needs an owner decision (for example:
accept and ignore `response_type`, `scope` and `redirect_uri` when they match the pushed request,
and keep refusing anything else).

## Status after the first FAPI 2.0 flow module

- Run: 17 of 67 module executions (the FAPI 2.0 discovery module twice, once per plan). Passed: 5
  discovery modules. Failed or interrupted: 12 flow modules (logout: F1-F3; FAPI 2.0: F4).
- Not run: 51 FAPI 2.0 flow modules. Each starts with the same authorization request and would stop
  at F4 before sign-in, so running them now adds load on the hosted suite without new information.
  They resume after an owner decision on F4.

### F4: owner decision and proposed fix (2026-11-25)

Owner decision: F4 is not fixed in this run; it is recorded, and the remaining modules are run as
they are, so their results show where each one stops.

Proposed fix, for a later change:

1. In `BasePushedAuthorizationNavigation#par_navigation?`, keep requiring `client_id` and
   `request_uri`, and additionally accept `response_type`, `scope` and `redirect_uri`.
2. When these optional parameters are present, compare them with the pushed request: same
   `response_type` (`code`), same `redirect_uri`, and a `scope` whose set equals the pushed scope.
   Refuse the request on any mismatch, and keep refusing every other parameter name.
3. Use only the pushed request's values afterwards (RFC 9126 section 4), so the query copies can
   never change the authorization.
4. Tests: exactly `client_id` + `request_uri` (accepted, unchanged); plus matching
   `response_type`/`scope`/`redirect_uri` (accepted); each optional parameter mismatched (refused);
   an unknown parameter (refused); an empty value (refused).
5. Rerun `fapi2-security-profile-final-happy-flow`, then the full FAPI 2.0 plan.

#### Implementation

On HEAD `a78de49b62ce2327765fdacb59208c3efc4cbee7` with existing uncommitted changes,
`base_pushed_authorization_navigation.rb`, `base_pushed_authorization_consumer.rb`, and
`base_visa_cookie_bootstrap.rb` accept matching query copies without using them as
authorization input. Comparison runs under the existing PAR lock before ticket creation or
consumption. Both authorization ADRs now describe the browser query contract.

`visa_par_query_copies_test.rb` passed (4 runs, 348 assertions). The requested regression
files plus the consumer and new integration tests produced 65 runs, 1,514 assertions,
3 failures, and no errors or skips. With only this implementation reverted and the new test
omitted, the same seed reproduced the same three failures (61 runs, 1,166 assertions):
the Passkey and Google Auth return paths (lines 623 and 645 of
`oauth_pushed_authorization_requests_controller_test.rb`) and the non-PAR Jump redirect
expectation (line 240 of `visa_authorization_start_boundary_test.rb`). RuboCop passed on
all four changed Ruby files. Brakeman reported no warnings or errors. The known keyset
installer failure was outside this run. The OpenID Conformance Suite was not rerun.

Follow-up within the approved regression scope: the Passkey browser test now supplies an
identifier and expects HTTP 410 for an expired owned attempt. The authorization boundary
test now distinguishes omitted nonce (valid input, still requires PAR) from malformed
fields (Jump protocol error after target validation). No production behavior was changed
for these regressions. The Google return failure did not recur, including with its original
seed, and no Google code or test was changed. The same six test files passed on seeds
52237 and 59699 (65 runs, 1,654 assertions, no failures, errors, or skips on each run).
RuboCop passed on all six changed Ruby files, and Brakeman reported zero warnings and errors.

### F5: negative tests that end on an error page need a screenshot upload

`ensure-unsigned-authorization-request-without-using-par-fails` sends the browser to
`/oauth/authorize` without PAR. Visa refused correctly and rendered
`{"error":"invalid_request","error_description":"pushed authorization request is required"}` in
the browser instead of redirecting. Showing an error page is permitted when the request cannot be
answered by redirect, and the suite then waits for a screenshot of that page as evidence for manual
review. The agent stopped the module before uploading one, so it is recorded as interrupted although
Visa's behaviour matched the expectation. Completing it needs a rerun with a screenshot upload.

### F6: switching from sign-in to sign-up inside an OIDC flow works only for the Base client

During the owner's attempt in `par-without-duplicate-parameters`, the email sign-in form returned
`422` five times (`PATCH /sign/in/email`), and switching to sign-up (`POST /sign/toggle`, then
`GET visa.umaxica.app/oidc/toggle`) ended in `400` with "認証結果を確認できません。ログインを最初からやり直してください".

Cause: `Visa::App::Oidc::TogglesController#show`
(`app/controllers/visa/app/oidc/toggles_controller.rb`) accepts the switch only when
`transaction.client_id == "base-app-ww"`. Any other client, including the conformance clients,
cannot switch to sign-up mid-flow.

- For conformance runs, the workaround is to sign in with an existing test account instead of signing
  up during the flow.
- Whether other first-party or external RPs should support the switch is a product decision; the
  hard-coded client ID is recorded here, not changed.

## Final status (2026-11-25)

All 67 modules were run at least once. Result per distinct module (corrected 2026-11-25 after
recounting the table; an earlier summary said 19/2/12/34): 15 passed (16 passing runs, because the
FAPI 2.0 discovery module passed in two plans), 2 skipped (permitted), 11 logout flow modules failed
(F1-F3), 39 FAPI 2.0 modules did not complete (F4 for most; F5 screenshot needed for two; F6 for
`par-without-duplicate-parameters`). `par-without-duplicate-parameters` reached the sign-in page but could not finish: the
owner had no test account, switching to sign-up inside the flow fails (F6), and the owner reported
that creating an account outside the flow did not work either in this session (cause not
investigated). That module is left unfinished by owner decision.

Open items, in order:

1. F4: accept and ignore matching `response_type`, `scope` and `redirect_uri` after PAR (fix
   proposed above); then rerun the FAPI 2.0 plan.
2. Provide a working test account (investigate the stand-alone sign-up failure).
3. F5: rerun the two error-page modules and upload screenshots.
4. F1-F3: decide whether the OIDC logout plans are in scope for a PAR-, DPoP- and
   `private_key_jwt`-only OP.
5. F6: decide whether the sign-in/sign-up switch should serve clients other than `base-app-ww`.
6. Rotate the conformance client keys
   (`plans/2026-11-25-oidf-conformance-client-key-rotation-backlog.md`).

## Skipped modules: review (2026-11-25)

- `test-claims-parameter-identity-claims`: skipped because Discovery omits
  `claims_parameter_supported`. Code review showed the parameter is deliberately restricted to the
  canonical step-up request and every other use is rejected. The owner chose to keep this; the
  decision and its trade-offs are recorded in `adr/oidc-claims-decision.md`.
- `ensure-holder-of-key-required-at-non-alias-token-endpoint`: skipped because Discovery has no
  `mtls_endpoint_aliases`. Visa uses DPoP, not mTLS, for sender constraint, so the module does not
  apply. No change needed.

## F4 acceptance (2026-11-25, after the Codex implementation)

Server restarted from the working tree with the F4 change. Results against the hosted suite:

| Check | Result | Log |
|---|---|---|
| Config OP discovery still passes | PASSED (36 success) | VXZq3xi8jz7tgpI |
| FAPI 2.0 discovery still passes | PASSED (27 success) | rve4N0cjGyISK6q |
| `happy-flow`: suite authorize URL with `client_id`, `request_uri`, `redirect_uri`, `response_type`, `scope` | reaches `auth.umaxica.app/sign/in` (previously `400`); stopped there, no test account | cKtMnGle7RgtAl9 |
| Same flow with `scope` changed to add `phone` | `400`, refused | SnzJewxisqRzpWu |
| Same `request_uri` with an extra unknown parameter `foo=bar` | `400`, refused | SnzJewxisqRzpWu |
| Same `request_uri`, original URL, after the two refusals | reaches `auth.umaxica.app/sign/in`: refused requests did not consume the single-use `request_uri` | SnzJewxisqRzpWu |

Verdict: F4 is fixed for the acceptance points 1, 2 and 4 of the work order
(`plans/2026-11-25-codex-f4-par-authorize-query-prompt.md`). Point 3, rerunning every FAPI 2.0
module that previously stopped at F4, is blocked: those modules now continue to sign-in and need a
working test account, which is still missing (see the final status above).

### F5 resolution and expired request_uri check (2026-11-25)

Owner decisions: logout plans stay out of scope until sign-in works; the two local test failures
(`acceptance_wu02_client_assertion_audience_test.rb:13` expecting `unauthorized_client` but
receiving `invalid_grant`, and the pre-existing failures named in the F4 implementation note) are
not investigated in this run.

- `ensure-unsigned-authorization-request-without-using-par-fails`: rerun; the agent captured the
  browser page showing `{"error":"invalid_request","error_description":"pushed authorization request is required"}`
  and uploaded it through the suite's image uploader. Result: REVIEW, finished (log YkHuQ2viqXj9c61).
- `par-attempt-to-use-expired-request_uri`: rerun after the F4 fix and allowed to finish its expiry
  wait. The browser then opened an authorize URL whose query copies match the pushed request; Visa
  answered `400` ("認証要求を確認できません。ログインを最初からやり直してください"). Because F4 no longer refuses
  matching copies (see F4 acceptance), the refusal comes from request_uri expiry. Screenshot
  uploaded. Result: REVIEW, finished (log N4ht0GSDEj3MUqM).

REVIEW means the suite ran to completion and the screenshot awaits manual review by the OpenID
Foundation during certification; it is not a failure.
