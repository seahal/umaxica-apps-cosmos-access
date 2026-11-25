# CloudFront TLS 1.3 for the FAPI Login Profile (2026-11-18)

Owner: Access. Status: decided (owner), deferred until the AWS edge is built. Stored in
`docs/backlog/` at the user's request.

## Decision

TLS for the FAPI 2.0 login profile (`specs/base-app-fapi-login/spec.md`) is terminated at Amazon
CloudFront, not in Rails. The viewer protocol is **TLS 1.3 only**. FAPI 2.0 allows TLS 1.2 with a
restricted cipher list, but TLS 1.3 alone removes that list from review.

## Scope

- Public Visa and Auth hosts (browser front channel).
- The Base-to-Visa back channel: PAR, token and JWKS requests. If Base reaches Visa without
  CloudFront, that path needs the same TLS 1.3 guarantee and is listed separately.
- The CloudFront-to-origin leg uses verified HTTPS; an HTTP origin is not acceptable for this
  profile.

## Follow-up when selected

- Choose the CloudFront security policy that permits only TLS 1.3 on viewer connections and record
  its name.
- Confirm HSTS and the canonical host/forwarded-header handling so Rails derives the issuer from
  configuration, not from client-supplied headers.
- Verify from outside: a TLS 1.2 handshake to each host fails; TLS 1.3 succeeds; the certificate
  chain validates.
- Record the evidence in the spec's AC-7.

## Deployment acceptance for login traffic

Inventory Base start/callback and JWKS, Visa and Auth viewer endpoints, Base-to-Visa PAR/token/JWKS
and every CloudFront-to-origin leg separately. Verify viewer TLS 1.3 policy, backchannel TLS,
verified HTTPS and permitted protocols/ciphers on each origin connection. Block direct public origin
bypass and plaintext downgrade. Keep public JWKS caching separate from session routes.

Disable caching for start, callback, authorize, result, admission, credential, PAR/token and their
redirects/errors (minimum, default and maximum TTL zero, including error caching). Forward the
required cookies, query and response Set-Cookie, Origin, Fetch Metadata, Sec-Purpose and endpoint-
specific Authorization/DPoP headers to their intended recipient. Keep no-store at origin. Test with
two isolated browsers via the deployed CDN and sanitized origin observations; no redirect, error or
cookie can be replayed by the edge.
