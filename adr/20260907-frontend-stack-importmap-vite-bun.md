# ADR: Explicit Importmap/Propshaft and Vite Rails stacks

- Status: accepted
- Date: 2026-09-07

## Access supersession (2026-11-23)

Access now uses server-rendered ERB with Importmap and Propshaft only. Its Vite stack and build have
been removed under `adr/cosmos-identity-without-inertia.md` and
`docs/backlog/2026-11-19-remove-inertia-rails.md`.

The remaining decision below is a historical description of Access before this supersession; its
Vite stack requirements no longer apply to this repository.

`config/frontend_stacks.yml` is authoritative. Rails application layouts use Importmap, Propshaft,
ERB, Turbo, and Stimulus. Inertia layouts and Vite-owned content use Vite Rails. A surface must not
load the other stack. Bun is only the package manager and script runner; Vite, Vitest, Playwright,
and TypeScript remain the tools.
