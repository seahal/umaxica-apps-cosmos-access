# CSRF protection rethink

## 2026-11-21 owner instruction

On 2026-11-21 the owner asked to reconsider this application's CSRF protection as a whole.

Current state: each surface root controller declares `protect_from_forgery using: :header_or_legacy_token, with: :exception`. Rails 8.2 accepts a request on its `Sec-Fetch-Site` header and falls back to the session authenticity token when that header is `none` or missing. Some surfaces add custom checks that always require a token on unsafe requests (for example `require_authenticity_token_for_unsafe_request!`). Pages carry the token in `csrf_meta_tags` and hidden form fields, and fetch calls send it as `X-CSRF-Token`.

Questions to settle:

- Strategy: decide between `:header_only` (Fetch Metadata only, no token) and keeping the legacy token fallback. State which clients need the fallback, if any.
- Custom token checks: list every check that requires a token beyond the Rails strategy, and decide whether each one stays. With `:header_only`, Rails no longer embeds tokens, and these checks would refuse every request.
- Stale tokens: after `reset_session` (sign-in, sign-out), a page that is still open holds an old meta-tag token. Decide how a long-lived client page refreshes it.
- Coverage: the test environment disables or relaxes forgery protection in some repositories (`allow_forgery_protection`). Decide what runs with protection on, and add tests that refuse cross-site unsafe requests on every surface.
- Inertia: on 2026-11-21, inertia_rails' `XSRF-TOKEN` cookie was turned off because its fixed name cannot carry `__Host-`. Inertia requests now send `X-CSRF-Token` from the meta tag. Confirm this stays correct under the chosen strategy. (Applies to surfaces that use Inertia.)

The Inertia transport note above is superseded for Access by the 2026-11-23 removal. Access uses
Rails forms and no longer has an Inertia request transport; the broader CSRF strategy review remains
open.

Done when: the chosen strategy is recorded as a decision, every surface follows it, and tests enforce it.

## 2026-11-25 Auth controller inheritance and token-required scope

During the Auth WebAuthn browser-module work, the owner chose to require an authenticity token only
on the passkey flows' dedicated options and result POSTs. Keep that change scoped to those flows;
leave other Auth endpoints and Visa on their current verification behavior.

The broader Auth-only policy remains open for review. `Auth::App::BareController` and
`Auth::Org::BareController` are used by bare probe endpoints, while the ordinary Auth controllers
inherit the root `::ApplicationController`, which is also used by Visa and other surfaces. A
repository-wide Auth policy therefore needs an explicit Auth App/Org normal-controller boundary
and a reviewed migration of its consumers; changing the shared root would cross surface boundaries.

The locked Rails implementation also distinguishes failure handling from verification: `with:
:exception` selects the failure strategy, while `using:` selects the Fetch Metadata verification
strategy. The built-in `:header_only` and `:header_or_legacy_token` modes do not mean “always require
a token.” A future decision must choose the Auth-wide token contract and implementation, preserve
Origin and Fetch Metadata checks, identify non-browser clients that need a different contract, and
update the CSRF strategy invariant and boundary coverage. Do not infer that decision from the
passkey-only token gate.
