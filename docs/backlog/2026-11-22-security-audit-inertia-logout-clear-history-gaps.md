# Remaining Inertia logout screens bypass `router.clearHistory()` on RP redirects and App indeterminate exits

Status: resolved on 2026-11-23 by the Access Inertia removal.
Baseline: `eda79a9a2e3899f47aab3b547fb4e4d00a38e496` plus working tree.
Related: [`2026-11-19-remove-inertia-rails.md`](2026-11-19-remove-inertia-rails.md),
[`2026-11-20-visa-logout-screens.md`](2026-11-20-visa-logout-screens.md),
[`adr/cosmos-identity-without-inertia.md`](../../adr/cosmos-identity-without-inertia.md).

## Affected locations

- `config/frontend_stacks.yml:9-11` (`visa/app/inertia`, `visa/org/inertia`)
- `app/controllers/concerns/sign_oidc_logout.rb:267-276`, `290-297`
- `app/controllers/concerns/sign_out_notice.rb:75-82`
- `app/controllers/concerns/visa_app_oidc_logout_endpoint.rb:59-61`
- `app/controllers/concerns/visa_org_oidc_logout_endpoint.rb:59-65`
- `src/layouts/SurfaceLayout.tsx:25-31`

## Observation

1. **Cross-origin RP redirect exits**: In `SignOidcLogout#finish_oidc_committed_logout` and
   `complete_no_hint_logout_without_op_session!`, when `post_logout_redirect_uri` is present,
   `clear_oidc_logout_browser!` sets `session[:inertia_clear_history] = true` and immediately
   responds with `303 See Other` through Jump. Because no Inertia page renders on the Visa origin
   afterward, `SurfaceLayout.tsx:27-31` never invokes `router.clearHistory()`.
2. **App indeterminate exit**: `SignOutNotice#render_sign_out_indeterminate!` sets
   `session[:inertia_clear_history] = true` and delegates to
   `VisaAppOidcLogoutEndpoint#render_oidc_rp_logout_indeterminate`, which returns `render plain:`
   (HTTP 503) rather than an Inertia page, so `router.clearHistory()` does not run on App.

## Mitigating context

`config/initializers/inertia_rails.rb:8` enables `config.encrypt_history = true`, Visa authority
controllers enforce `Cache-Control: no-store`, `InertiaXsrfCookieSuppression` suppresses the
non-`__Host-` `XSRF-TOKEN` cookie, and current logout props carry only UI copy and links rather than
PII or secrets.

## Recommended remediation

Complete the migration of the remaining six Visa App/Org OIDC logout screens to server-rendered ERB
views per `adr/cosmos-identity-without-inertia.md` and `2026-11-19-remove-inertia-rails.md`, then
remove `inertia_rails`, `@inertiajs/*`, `session[:inertia_clear_history]`, and the `visa/*/inertia`
layouts.

## Resolution

Visa logout now renders ERB or plain responses, clears the Rails session directly, and keeps the
authority's `Cache-Control: no-store` policy. Visa application layouts disable Turbo page snapshots,
and logout forms force ordinary browser requests. The request/session flag and Inertia middleware
are gone. Verification is recorded in the removal evidence linked from the related backlog.
