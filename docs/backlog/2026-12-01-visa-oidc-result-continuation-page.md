# Visa OIDC result continuation page: remove or document

Status: Backlog; recorded at the user's request on 2026-12-01. No implementation change is
authorized by this entry. Owner: Access (Visa App). Related:
[`2026-11-28-visa-op-session-invisible-on-cross-site-entry.md`](2026-11-28-visa-op-session-invisible-on-cross-site-entry.md),
[`2026-11-27-visa-sign-in-resolution-post-400-root-context-mismatch.md`](2026-11-27-visa-sign-in-resolution-post-400-root-context-mismatch.md),
`adr/session-token-hardening-baseline.md`, `adr/root-login-establishment-boundary.md`.

## What the page is

`app/views/visa/shared/continue_oidc_result.html.erb` renders one link back to the same
`GET /oidc/result` URL. `BaseFapiAuthorizationResult#show`
(`app/controllers/concerns/base_fapi_authorization_result.rb`) renders it instead of the plain
`400` only when all of these hold:

- the result browser binding is rejected with `return_binding_mismatch` and reason
  `root_session_missing` (the admission binding recorded a Visa root, but the result request
  presented none);
- `Sec-Fetch-Site` is `cross-site`;
- the OP session lookup failed with `:missing_access_token`.

Intent (inferred from code): the `SameSite=Strict` Visa root cookies are withheld on a redirect
chain that crossed sites, so one user click turns the request into a same-site navigation that
carries them. The retried request runs every check again; the page itself relaxes none.

The page arrived in checkpoint commit `74fb23889` (2026-11-29). No ADR, spec, security document or
checklist describes it, and no test is known to cover it.

## Observation that raised the question (2026-12-01)

Firefox sign-in and sign-up through Google both failed at `GET /oidc/result` with `400`
(`visa.oidc.browser_binding.rejected`, reason `root_session_missing`). The admission bindings had
`base_token_id = 13` (a Visa root left over from an earlier sign-in), and the result request carried
no root cookie: Visa did not query `client_tokens`. A temporary diagnostic log showed
`Sec-Fetch-Site: none`, `Sec-Fetch-Mode: navigate` and `Sec-Fetch-Dest: document`, so the
continuation page condition did not match and Firefox received the plain `400`. Chromium succeeded
because its bindings had `base_token_id = NULL`. The diagnostic log has been removed.

## Decision to make

The owner wants Access to be as strict as possible.

1. If strict refusal is acceptable, remove the page and its branch. Then `root_session_missing`
   always ends in the refusal response, and the user restarts from the relying party.
2. If the page must stay, record it as an intentional exception: write the rationale and exact
   conditions in an ADR amendment or a security document, and add tests for the shown and not-shown
   cases.

## Questions to answer first

- How often does `root_session_missing` happen in normal use? It needs a Visa root that is still
  alive while the relying party starts a new sign-in. One known source is a logout that returned
  to the relying party without stopping the Visa root (see the 2026-11-28 entry, item 2, and the
  2026-12-01 logout observation in which every logout request had `db: 0.0`). Fixing that source
  may make the page unnecessary.
- Is a `cross-site`-only condition correct across browsers? Firefox sent `none` on the same
  redirect chain. Widening the condition to `none` would also cover a user-typed or bookmarked URL,
  which goes against the strict direction.
- Does the retried request add any risk, such as replaying the result reference, beyond the
  original request? It reuses the same `result_ref` and `transaction_ref`.
- Should `root_session_missing` instead end with an explicit, documented refusal page (ERB, not
  plain text) that tells the user to start again at the relying party?
