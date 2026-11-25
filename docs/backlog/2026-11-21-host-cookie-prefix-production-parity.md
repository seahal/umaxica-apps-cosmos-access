# __Host- cookie prefix production parity

## 2026-11-21 review

Release risk: high. Development and test use bare cookie names. Production uses the `__Host-` prefix: `__Host-session`, `__Host-auth_sid`, `__Host-auth_access`, `__Host-auth_refresh`, `__Host-auth_dbsc`. The prefixed path has never run end to end before production.

A static review on 2026-11-21 found no current defect: names come from the naming helpers, prefixed cookies use `path: "/"` with no `Domain`, and deletion options carry `secure` and `path`. Nothing guards these properties, so a regression would first show in production. Browsers silently drop a `__Host-` Set-Cookie that breaks the invariant, so sign-in or sign-out fails with no server error.

### Test coverage of the prefixed path

`JitSessionCookieConfig.force_secure?` returns `false` when `rails_env.test?` ([jit_session_cookie_config.rb](../../lib/jit_session_cookie_config.rb)). Integration and system tests therefore exercise only the bare names. Unit tests check only the name strings.

Done when: at least one integration test runs with secure cookies forced on and covers sign-in, refresh and sign-out. It asserts that every `__Host-` Set-Cookie has `Secure`, `Path=/` and no `Domain`, including the deletions.

### Name and Secure decided by different predicates

The cookie name comes from `force_secure?` (true outside development and test). The `Secure` attribute from `CoreCookieOptions` / `BrowserCookieOptions` comes from `production? || FORCE_SECURE_COOKIES || request.ssl?`. They agree today only because `production.rb` is the sole non-development environment and sets `assume_ssl`. Adding an environment such as staging can emit a `__Host-` name without `Secure`, which browsers reject.

Done when: both are derived from one predicate.

### Guard against hard-coded names

Add a check, such as a lint or a test, that rejects bare credential cookie literals (`"auth_sid"`, `"session"` and similar) outside the naming helpers. It must also reject `domain:` or non-root `path:` on prefixed cookies.
