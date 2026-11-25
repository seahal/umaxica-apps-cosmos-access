# Visa logout entry cookie comparison

The owner started another Base App logout in the development browser. The deployed Access source
included `18acdc9a611ac9d352114034bbc05964417d7fd7`. Governance HEAD was
`c1b771c62047458bd28237c59c89b93e59425d2d`. Both worktrees contained other edits. The new
`oidc.logout.entry_refused` event recorded realm `app`, reason `missing_access_token`, and the
canonical Visa end-session GET returned `403`. The browser stopped before final confirmation.

A loopback HTTPS probe started one Chromium and one Firefox session with disposable profiles and a
synthetic host-only `Secure; HttpOnly; SameSite=Strict` cookie. It compared a Base form POST with a
direct `303` to the same-site Visa host to a chain through a separate Jump site. The Jump branch
included the equivalent of Visa's return-token stripping `303` and region normalization `302`.

| Navigation                                            | Chromium sends cookie | Firefox sends cookie |
| ----------------------------------------------------- | --------------------- | -------------------- |
| Base POST redirects directly to Visa on the same site | Yes                   | Yes                  |
| Base POST redirects through Jump and on to Visa       | Yes                   | No                   |
| Navigation starts from a document on the Jump site    | No                    | No                   |
| User POST to Visa from the resulting Visa page        | Yes                   | Yes                  |

The direct request had `Sec-Fetch-Site: same-site` in both browsers, and the Jump arrivals had
`cross-site`. The Visa form POST had `same-origin`. The production routes and cookie policy were
unchanged. The probe checked browser transport only. Authorization, CSRF and any new continuation
screen would need their own verification after the route decision.
