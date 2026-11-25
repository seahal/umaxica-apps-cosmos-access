# Remove Inertia Rails from Access (NI-001 to NI-004)

Owner: Access. Status: implementation complete; acceptance verification remains open as of
2026-11-23. Governing decision:
[`adr/cosmos-identity-without-inertia.md`](../../adr/cosmos-identity-without-inertia.md), mandatory
no-Inertia amendment of 2026-11-19. Rules for agents and reviewers: `AGENTS.md` and `DESIGN.md`.

NI-001 through NI-004 are implemented in the current worktree. The Rails and JavaScript dependency
removal, deleted source/configuration, ERB history controls, and focused checks are recorded in
[`evidence/2026-11-23-remove-inertia-rails-L6R2.md`](../../evidence/2026-11-23-remove-inertia-rails-L6R2.md).
The full acceptance gates remain open because the Rails test socket is unavailable, the Rails
browser smoke is blocked by pending development migrations, `bin/ci` does not pass on this dirty
worktree, and production asset compilation cannot boot until a database provider is configured.

## Goal

Access renders every screen the Rails way: server-rendered ERB views, Rails form helpers and
ordinary requests, with Hotwire from the existing Importmap stack (`turbo-rails`, `stimulus-rails`,
`config/importmap.rb`) only where it is needed. No view, layout, controller, initializer or
dependency mentions Inertia when this backlog is done, and no screen depends on React or a Vite
build.

## Inventory at 2026-11-19

Recheck before starting; this is the state the item was written against.

| Area | Files |
| --- | --- |
| Inertia pages | `src/pages/visa/app/oidc/logouts/show.tsx`, `src/pages/visa/org/oidc/logouts/show.tsx` |
| Controllers rendering Inertia | `app/controllers/visa/{app,org}/oidc/logouts_controller.rb`, `app/controllers/visa/{app,org}/oidc/logouts/confirmations_controller.rb`, `app/controllers/visa/{app,org}/oidc/logouts/completions_controller.rb` |
| Concerns | `app/controllers/concerns/surface_inertia_page.rb`, `app/controllers/concerns/surface_chrome.rb`, `app/controllers/concerns/visa_app_oidc_logout_endpoint.rb`, `app/controllers/concerns/visa_org_oidc_logout_endpoint.rb` |
| Layouts | `app/views/layouts/visa/app/inertia.html.erb`, `app/views/layouts/visa/org/inertia.html.erb` |
| Configuration | `config/initializers/inertia_rails.rb`, `config/initializers/00_vite_bun.rb`, `config/vite.json`, `vite.config.ts`, the `vite` stack in `config/frontend_stacks.yml` |
| Ruby dependencies | `gem "inertia_rails"`, `gem "vite_rails"` in `Gemfile` |
| JavaScript dependencies | `@inertiajs/react`, `@inertiajs/vite`, `react`, `react-dom`, `react-aria-components`, `@vitejs/plugin-react`, `@types/react*`, `@testing-library/react`, `tailwindcss-react-aria-components`, `oxc-transform-react` and the Vite/Vitest scripts in `package.json` |
| Source tree | `src/**` (components, features, layouts, inertia, lib, styles, types) and its Vitest suites |

## NI-001 Rewrite the Visa OIDC logout screens as ERB

Replace each `render inertia:` in the Visa App and Org logout, confirmation and completion actions
with an ERB template under `app/views/visa/{app,org}/oidc/logouts/`. Keep every route, status
code, CSRF check, logout-target authorization, `Cache-Control: no-store` and redirect exactly as
they are; only the rendering changes.

- Forms use `form_with` or `button_to` with normal POST and POST/Redirect/GET.
- Pages follow the visual baseline in `DESIGN.md` (Auth App sign header, page column, controls and
  muted text links for cancel or return).
- Sign-out completion keeps `Clear-Site-Data` and drops `inertia_clear_history` and
  `clear_history:`.
- Delete the matching `src/pages/visa/**` file in the same change, with no compatibility layer.

Acceptance: controller tests assert the rendered HTML instead of Inertia props; back, forward and
reload after confirmation, completion and cancellation show no signed-in or ceremony data
(ADR rule 6).

## NI-002 Remove the Inertia controller and layout plumbing

After NI-001, delete `SurfaceInertiaPage`, the Inertia parts of `SurfaceChrome` (or the concern, if
nothing else uses it), the `visa/*/inertia` layouts, every `inertia_share`, and every write of
`session[:inertia_clear_history]`. Remove test helpers that read Inertia props
(`inertia_component`, `inertia_props`).

Acceptance: `grep -rni inertia app config test lib` returns nothing.

## NI-003 Remove Inertia, React and Vite dependencies and configuration

- `Gemfile`: remove `inertia_rails` and `vite_rails`, then run `bundle install` to update
  `Gemfile.lock`.
- `package.json`: remove the Inertia, React, React Aria, Vite and Vitest packages and scripts listed
  in the inventory, then update `bun.lock`. Keep `@hotwired/turbo-rails` and `@hotwired/stimulus`
  only if a Stimulus controller or Turbo setup still imports them through the build; otherwise
  Importmap is enough.
- Delete `config/initializers/inertia_rails.rb`, `config/initializers/00_vite_bun.rb`,
  `config/vite.json`, `vite.config.ts`, the `vite` stack in `config/frontend_stacks.yml` and the
  `src/**` tree.
- Update `config/ci.rb`, `bun run check`, Procfiles, Dockerfiles and the dev setup so no step
  builds or tests Vite assets.
- Remove the Inertia and React notes from `docs/design.md`, `docs/reference/react.md` and the
  `src/**` entry in the `AGENTS.md` rule index, and supersede `adr/inertia-rails-thin-adapter.md`
  and `adr/inertia-initializer-file-name.md` for Access.

Acceptance: `bin/ci` passes; the app boots and serves every screen without a Vite dev server or
build output; record the dependency removal and the boot check in `evidence/`.

## NI-004 Use Hotwire only within the history-safety rules

Hotwire is allowed, not required. Use it only where a screen gains something concrete:

- **Stimulus** for browser APIs a ceremony needs (WebAuthn, copy to clipboard, focus management).
  Controllers live in `app/javascript/controllers/` and are pinned through Importmap.
- **Turbo Drive** keeps page snapshots in memory for back and forward navigation, which reintroduces
  the history exposure the ADR removes. Every ceremony and signed-in layout sets
  `<meta name="turbo-cache-control" content="no-cache">`, and sign-out, withdrawal and session-change
  responses do a full page load (`data-turbo="false"` on their forms, or no Turbo on those layouts).
  Without this, do not enable Turbo Drive on a screen.
- **Turbo Frames and Streams** only for partial updates that need no client-held sensitive state.

Acceptance: a Stimulus or Turbo use is listed in the screen's change description together with the
reason; ADR rule 6 (back, forward and reload) passes with Turbo enabled.

## Order and size

NI-001 must come first and can be split per realm (App, then Org). NI-002 follows NI-001. NI-003
needs both. NI-004 applies throughout and closes with the final back/forward check.
