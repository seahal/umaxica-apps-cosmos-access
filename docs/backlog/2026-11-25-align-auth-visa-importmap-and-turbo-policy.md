# Decide Turbo/Hotwire policy and align Importmap loading across Auth and Visa

Status: Closed. [The Access Hotwire ADR](../../adr/access-without-hotwire.md) supersedes this proposal.

Access-owned removal is handled by the Hotwire hard cut. The WebAuthn replacement is separate.
The owner confirmed that Mission Control stays mounted with its private dependencies. The original review follows.

## Background

JavaScript loading is currently inconsistent between Visa and Auth views:

- Visa layouts (`app/views/layouts/visa/app/application.html.erb`,
  `app/views/layouts/visa/org/application.html.erb`) load `javascript_importmap_tags`
  (`app/javascript/application.js`, which imports `@hotwired/turbo-rails` and Stimulus
  `controllers`), though no Visa views currently use Stimulus controllers or Turbo frames/streams.
- Auth views (`app/views/auth/**`) do not share a common layout; only 4 passkey screens load
  `javascript_importmap_tags "controllers"` (Stimulus only, without Turbo), and
  `app/views/auth/app/base_app_telephone_registration_passkeys/show.html.erb` uses an inline
  `<script>` directly.
- `bin/importmap` is not present in `bin/`.

## Decisions needed

1. **Whether to use Turbo/Hotwire in Access**:
   - Evaluate whether Turbo Drive should be enabled, opt-in (`Turbo.session.drive = false`), or
     omitted entirely, considering:
     - Cross-origin redirects from Auth forms (to Visa or external IdPs such as Google, Apple, and
       Microsoft Entra ID), which fail with CORS under Turbo Drive unless `data-turbo="false"` is
       applied consistently.
     - Cloudflare Turnstile widget initialization/re-rendering behavior under Turbo Drive.
     - `adr/cosmos-identity-without-inertia.md` (normal requests and avoiding client-side history
       caching on ceremony screens).
2. **Aligning Auth and Visa view loading**:
   - Standardize how Importmap and Stimulus are loaded across Auth and Visa (and optionally migrate
     the inline passkey script in
     `app/views/auth/app/base_app_telephone_registration_passkeys/show.html.erb` to
     `passkey_controller.js`).
3. **Tooling (`bin/importmap`)**:
   - Restore `bin/importmap` from the `importmap-rails` install template if CLI pinning/auditing is
     needed (note: `importmap-rails` does not ship a Gem executable, so `bundle binstubs` does not
     generate it).
4. **Alternative: loading JS externally vs. removing Turbo/Hotwire**:
   - Removing `turbo-rails` touches `Gemfile`, `config/application.rb`, `config/importmap.rb`,
     `app/javascript/application.js`, `config/frontend_stacks.yml`, Visa layouts/views
     (`turbo-cache-control`, `data: { turbo: false }`), `DESIGN.md`, and 4 test files
     (`test/integration/layouts_stylesheet_test.rb`, `test/integration/layout_meta_tags_test.rb`,
     `test/integration/oidc_current_device_logout_test.rb`,
     `test/controllers/visa/app/sign/in/resolutions_controller_test.rb`).
   - Also evaluate whether sourcing required JS externally (rather than bundling/maintaining
     Turbo/Hotwire inside this Rails app) is a better fit for Access's minimal HTML + CSS approach.
5. **CSP and feature/script configuration file for Auth and Visa**:
   - Auth and Visa should avoid external scripts as much as possible to keep CSP strict and reduce
     external script exposure.
   - Consider introducing a dedicated configuration file to explicitly control CSP policies,
     external script allowances, and smartphone/browser-feature toggles (including turning them off
     by default where not needed).


