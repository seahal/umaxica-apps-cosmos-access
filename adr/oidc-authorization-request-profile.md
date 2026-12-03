# OIDC Authorization Request Profile

## Status

The owner approved the 2026-11-18 Base FAPI amendment below.

**Accepted (2026-10-23); amended 2026-10-24 for WU-39 and 2026-11-14 for the first-party Base
front-channel ID Token profile.** Owner decisions D-145, D-146, D-147, D-148, D-149 of the 2026-10
authentication cycle remain implementation work in WU-42 and WU-43; this record is the current
request-validation contract and does not by itself certify runtime conformance.

Flow-selection rationale and reconsideration criteria are extended by
[OIDC Authorization Code Only](oidc-authorization-code-only-implicit-and-hybrid-non-adoption.md)
(Accepted 2026-10-24). This ADR continues to own request-validation and error contracts.

## Decision

1. **Required request parameters:** every client except `base-app-ww` and `base-org-ww` uses
   `response_type=code`, `client_id`, `redirect_uri`, `scope` containing `openid`, `state`, `nonce`,
   `code_challenge`, and `code_challenge_method=S256`. The two registered Base clients use only
   `response_type=id_token` for sign-in and sign-up, with `client_id`, `redirect_uri`, `scope`
   containing `openid`, `state`, and `nonce`; they MUST NOT send PKCE parameters. Base Code
   fallback, `id_token` for another client, `id_token token`, and all Hybrid response types are
   refused. Requiring `state` and `nonce` is a UMAXICA profile restriction the specifications
   permit; every RP is first-party. The Base response and its mitigations are defined in the
   [front-channel ID Token amendment](oidc-authorization-code-only-implicit-and-hybrid-non-adoption.md).
2. **`redirect_uri`** (OIDC Core 1.0 §3.1.2.1, RFC 6749 §3.1.2, RFC 9700 §2.1, §4.1): compared with
   the URIs registered for the `client_id` by simple string comparison — no prefix, suffix,
   wildcard, normalization or added query. A missing, unregistered or mismatched `redirect_uri`, or
   an unknown `client_id`, is refused locally and **no error is redirected to it** (RFC 6749
   §3.1.2.4, §4.1.2.1). The authorization code is bound to `client_id` and `redirect_uri`; the token
   endpoint requires the same value.
3. **Errors after a valid client and `redirect_uri`** are returned to the registered `redirect_uri`
   with `error`, optional `error_description`, `state` when the request carried one, and `iss` (RFC
   6749 §4.1.2.1, OIDC Core §3.1.2.6, RFC 9207). The registered URI is kept as is and response
   parameters are appended to any registered query.
4. **`prompt`:** Discovery advertises `prompt_values_supported` per realm — APP/COM `none`, `login`,
   `create`; ORG `none`, `login`. An unsupported value or any combination of values gets a direct
   HTTP 400 `invalid_request` naming `prompt` (Prompt Create 1.0 §4.1); this is the one exception to
   point 3.
5. **Token endpoint:** for Code clients, a `redirect_uri` or client mismatch and a `code_verifier`
   that does not match the stored challenge are `invalid_grant` (RFC 6749 §5.2, RFC 7636 §4.6); a
   missing `code_verifier` is `invalid_request`. A malformed `code_challenge` (not 43 base64url
   characters) is `invalid_request`. Base sign-in and sign-up do not use the Token Endpoint.
6. **Registration-time validation:** every registered `redirect_uri` is absolute, has no fragment,
   uses TLS for web RPs and carries no reserved query key (UMAXICA hardening). A doubtful
   registration fails the boot.
7. **Accepted risk:** whether a Jump-forwarded authorize request keeps `redirect_uri` byte-identical
   is judged in the Jump integration test; until then exact matching refuses any altered value, so
   the residual is a failed sign-in, never a wrong delivery.
8. **Visa endpoint separation (2026-10-25):** `/oauth/authorize` starts authorization only. HEAD and
   the presence of `result`, `result_ref`, `transaction_ref`, `cancellation_ref` or `switch_handoff`
   receive a local HTTP 400 before protocol validation or allocation, including blank values. These
   are transport-boundary refusals, not the post-validation errors in point 3. Results, Cancel and
   Switch use their dedicated `/oidc/*` navigation resources under
   [Design D](sign-in-path-continuation-protocol.md), as required by WU-12/WU-13 and the retained
   continuation-parameter refusal in WU-42. This adds no legacy receiver or compatibility route.

## References

- [RP OIDC state and return target](rp-oidc-state-and-return-target.md)
- [OIDC RP scope](oidc-rp-scope-umaxica-tlds-only.md)
- [Authentication checklist](../docs/checklists/authentication.md#auth-31)

## Parameter multiplicity amendment (2026-11-10)

Owner-approved Access acceptance work rejects repeated recognized authorization parameters before
transaction allocation, including equal values, encoded names, and repetitions across query and POST
form fields. Repeated client_id or redirect_uri cannot establish a trusted target and receive a
local invalid_request. For other recognized parameters, client and exact redirect registration are
validated first; the registered target receives invalid_request. Unknown parameter names remain
ignored. The same refusal applies to both App and Org; normal CSRF and rate limits remain in force.

## Accepted amendment (2026-11-18)

This amendment governs the Base FAPI scope described below.

Remove the Base front-channel id_token exception introduced on November 14. The target profile for
Base is authenticated PAR, response_type=code, PKCE S256, private_key_jwt and DPoP. Browser
authorization requires one `client_id` and one `request_uri`. It also accepts one copy each of
`response_type`, `scope`, and `redirect_uri` when they match the pushed request. Redirect URI and
response type match exactly. Scope matches as an unordered set of nonempty, unique, space-separated
tokens. Visa uses only the pushed values and refuses other query parameters. Visa returns
code/state/iss or error/state/iss to the registered redirect URI. Base obtains the ID token by
authenticated code exchange and validates it before committing its local session. Advertise only
supported response types.

## Accepted amendment (2026-12-03): query state omitted from the pushed request

Browser authorization may also carry one `state` query parameter. When the pushed request stored a
state, that copy must be identical and only the pushed value is used. When the pushed request
omitted state, a query `state` is ignored and is not returned to the relying party. A mismatch is
refused without consuming the `request_uri`, and the error page names the parameter. This is the
behavior FAPI 2.0 Security Profile Final expects from `state-only-outside-request-object-not-used`.
Every other query parameter remains refused.

## Owner decision (2026-11-18): mandatory FAPI rollout

The owner requires FAPI first for Base App and then for every other first-party Visa RP registration
across App and Org. Inventory the full registry, including Core, Palm, Edit and Warp. Enable only
migrated registrations. Each must enforce authenticated PAR, code + PKCE S256, private_key_jwt, DPoP
and issuer validation through every entry point. Delete superseded Visa/RP login handlers,
front-channel ID-token issuance and callback branches, legacy registration options and compatibility
switches during implementation. Remove fixtures and tests that require successful legacy login. Keep
rejection coverage at the supported endpoint. Shared helpers used by the FAPI path remain in scope
for reuse. An unmigrated RP stays disabled until its browser journey and applicable conformance
checks pass. Record results per registration. Base passing proves only the first milestone;
completion requires every target registration to pass or be retired.

### Discovery contract for enabled first-party issuers (N-9)

Publish require_pushed_authorization_requests=true, pushed_authorization_request_endpoint equal to
the realm's canonical absolute HTTPS PAR URL, dpop_signing_alg_values_supported=["PS256"],
token_endpoint_auth_methods_supported=["private_key_jwt"],
token_endpoint_auth_signing_alg_values_supported=["PS256"],
id_token_signing_alg_values_supported=["PS256"], subject_types_supported=["public"], and jwks_uri
equal to the issuer's configured absolute HTTPS public signing-key URL. Also publish
code_challenge_methods_supported=["S256"], authorization_response_iss_parameter_supported=true and
response_types_supported=["code"]. Assert exact types, array membership and endpoint/issuer mapping
through the public metadata URL. Exercise advertised PAR/code/DPoP and reject direct authorization,
Bearer downgrade, legacy client auth and cross-realm substitution on every enabled registration.
Publish this profile only when the routes actually enforce it.
