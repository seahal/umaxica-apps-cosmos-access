# Cosmos Access

Access owns Auth credential ceremonies and the Visa OpenID Provider for App and Org.
See `README.md` for the Rails application's host and routing boundaries.

## Before changing files

1. Match the paths **and** the behavior involved against the index below. Read every applicable
   file before editing or making a policy decision. A path match or a concern match is sufficient.
2. Resolve `generic/` and `project/` under `.agents/harnesses/rules/`. Open the referenced
   files with a file-reading tool. For any Rails implementation change, also read
   `generic/rails-change-discipline.mdc`.
3. Follow required references and check the index again if the scope changes. If required
   guidance is missing or conflicts, identify the affected decision and continue independent work.
   Maintain this root index as the repository's only harness router.

## Application contracts

- Isolate routes, controllers, views, authorization, sessions and state by surface. Share through
  explicit existing abstractions. Preserve ownership checks, authentication, authorization,
  verification, rate limits and security-sensitive execution order.
- Use parameterized queries, contextual escaping and sanitization. Protect CSRF, XSS and SSRF
  boundaries. Keep credentials, tokens, cookies and sensitive request or authorization data out of
  diagnostics.
- Keep orchestration, domain logic, persistence and presentation with their owners. Pass request
  state explicitly. Class variables, globals and `Thread.current` can leak it between requests.
- Fail visibly on invalid state, unsupported flows or missing prerequisites. Read required Ruby
  configuration with one-argument `ENV.fetch("NAME")` and optional values with `ENV["NAME"]`
  and an explicit nil branch. Keep defaults in configuration and test-only behavior out of production.
- Model persistent states explicitly with NOT NULL columns, enums or status reference tables.
  Booleans are NOT NULL. Never branch on a persisted NULL to infer a decision or state.
- Preserve external contracts, persistent data, identity state and audit history. Store authoritative
  audit, security, compliance and purchase events as records. Keep migrations bounded and record
  transition exit conditions. Report existing violations and keep remediation within scope.
- Render screens with Rails forms and server-rendered ERB. Keep Inertia, React, Vite and Hotwire out of new work. Existing Hotwire usage is removal-only. Use surface-local, dependency-free Propshaft ES modules for browser APIs. Keep scripts and handlers out of inline HTML.

## Task rule index

- Paths: `app/controllers/**`, `config/routes.rb`, `config/routes/**`. Concern: endpoints, routing or authentication. Load: `generic/routing.mdc`, `project/surfaces.mdc`, `project/browser-rp-contract.mdc`, `generic/authentication-boundaries.mdc`, `docs/architecture/controller-lifecycle.md`.
- Paths: `app/controllers/**`. Load: `generic/controllers.mdc`, `project/controller-inheritance.mdc`.
- Paths: `config/routes.rb`, `config/routes/**`. Concern: authentication workflows. Load: `generic/no-workflow-drift.mdc`, `generic/no-silent-fallback.mdc`.
- Concern: sign-in, session issuance/limits, login cooldown or sign-out. Load: `project/session-issuance.mdc`, `generic/lifecycle-transition-writers.mdc`, `adr/root-login-establishment-boundary.md`.
- Paths: `config/frontend_stacks.yml`, `package.json`, `Gemfile`. Concern: frontend dependency or stack changes. Load: `adr/cosmos-identity-without-inertia.md`, `adr/access-without-hotwire.md`. These paths must keep Access on Propshaft and must not reintroduce Inertia, React, Vite or Hotwire.
- Paths: `app/views/**`, `app/assets/**`, `app/javascript/**`. Concern: appearance, layout, styling or interaction design. Load: `DESIGN.md`, the canonical owner of appearance and experience where guidance overlaps.
- Paths: `openapi/**`. Concern: JSON API endpoints, error responses or API versioning. Load: `docs/reference/api-design-standards.md`.
- Paths: `test/**`. Concern: any behavior change. Load: `generic/testing.mdc`, `generic/no-test-only-code.mdc`, `project/static-invariant-guards.mdc`.
- Paths: `config/**`, `.env*`, and any file whose diff reads or assigns `ENV` (including `app/`, `lib/`, Rake and `test/` code). Load: `generic/no-silent-fallback.mdc`, `generic/fail-fast.mdc`, `adr/env-fetch-without-default.md`.
- Paths: `Gemfile`, `Gemfile.lock`, `package.json`, `bun.lock`, `config/environments/**`, `config/initializers/**`. Concern: dependency, tooling or mounted-engine setup. Load: `project/no-environment-tests.mdc`, `adr/no-test-suite-for-environment-construction.md`.
- Paths: new files under `app/` outside `app/models/` and `app/controllers/` (for example `app/services/`, `app/operations/`, `app/values/`, `app/adapters/`, `app/policies/`, `app/queries/`, `app/resolvers/`, `app/forms/`, `app/presenters/`, `app/serializers/`), or under `lib/`. Load: `project/value-object-boundaries.mdc`. Apply by architectural role; adding a framework test case or migration alone does not trigger this rule.
- Paths: `db/*migrate/**`, `db/*structure.sql`, `db/*schema.rb`. Load: `generic/migrations.mdc`, `generic/rails-change-discipline.mdc`, `generic/data-shape-design.mdc`.
- Paths: `app/serializers/**`, `openapi/**`. Concern: persistent data or JSON shapes. Load: `generic/data-shape-design.mdc`.
- Concern: identifier generation, public references or identifier constraints. Load: `project/identifiers.mdc`.
- Paths: `app/controllers/auth/**`, `app/policies/**`, `test/security/**`. Concern: authentication, authorization, sessions, tokens, credentials, cryptography, CSRF/CORS/CSP, or a refactor touching more than one surface. Load: `generic/absolute-rules.mdc`, `generic/no-silent-fallback.mdc`, `generic/fail-fast.mdc`, `project/regression-guards.mdc`.
- Concern: invariants, preconditions, unexpected state or strict/lenient behavior. Load: `generic/fail-fast.mdc`; raise on broken invariants instead of swallowing failures or guessing substitutes.
- Concern: renaming, moving, replacing, removing, restructuring or migrating an existing implementation. Load: `generic/no-compatibility-layer.mdc`.
- Paths: `docs/runbooks/**`. Concern: operator procedures for deployed environments, shared databases or external providers. Load: `docs/runbooks/README.md`. Keep runbooks in `docs/runbooks/` and update affected procedures in the same change.
- Paths: `compose*.yaml`, `.devcontainer/**`. Load: `docs/operations/development-host-port-exposure.md`.
- Paths: `docs/mermaid/**`. Concern: state machines, flow/status columns or state/status writers. Load: `generic/lifecycle-transition-writers.mdc`, `docs/mermaid/README.md`. Establish the affected axis's owner from the inventory. Compare the owning diagram and transition inventory with code; update affected descriptions in the same change when behavior changes. For axes owned by the IdP inventory, use `docs/mermaid/idp-*.mmd` and `docs/mermaid/idp-state-machine-transition-inventory.md`. Add an owned inventory entry and diagram for each new axis. Resolve unclear ownership before assigning an axis to an inventory.
- Concern: user-facing notices, alerts or feedback (including any `flash` use). Load: `generic/no-flash-messages.mdc`.
- Paths: `config/locales/**`, and any file whose diff adds or changes a `t`/`I18n.t` call. Load: `docs/architecture/i18n.md`, `adr/i18n-explicit-translation-keys.md`.
- Concern: Google, Apple or Microsoft Entra ID sign-in buttons and branding. Load: `docs/reference/third-party-sign-in-button-requirements.md`.
- Concern: consulting external technical sources. Load: `generic/source-policy.mdc`.
- Paths: `adr/**`, `docs/**`, `plans/**`, `research/**`, `specs/**`, `evidence/**`, `.agents/**`, `*.md`. Concern: code comments or test names. Load: `generic/repository-language.mdc`.
- Paths: `README.md`. Load: `project/readme-authoring.mdc`, `generic/repository-language.mdc`.
- Concern: logging, audit records, telemetry or analytics (including any `Rails.logger` or audit-record write). Load: `adr/application-logging-boundary.md`, `docs/security/observability-boundary.md`.
- Paths: `app/controllers/concerns/**`, `app/models/concerns/**`. Concern: reviewing or refactoring a Rails Concern, including visibility and `included do` hooks. Load: `generic/rails-concerns.mdc`, `docs/architecture/method-visibility-and-concerns.md`.
- Concern: behavior changes covered by `docs/checklists/`. Load: `project/acceptance-checklists.mdc`.
- Concern: non-trivial decisions, plan deviations or handoff context. Load: `generic/implementation-notes.mdc`, `project/repository-knowledge-tree.mdc`.

For non-trivial architecture, routing, authentication, authorization, database, preference, surface
or service-layer work, use `project/repository-knowledge-tree.mdc` to select and prioritize relevant
material under `research/`, `adr/`, `specs/`, `plans/` and `docs/`.

## Working with this repository

- For review, diagnosis and planning, report findings in the conversation. For implementation,
  finish the requested change, its affected documentation and proportionate verification.
  Preserve unrelated work. Obtain approval for destructive actions, external writes, purchases,
  material scope changes and irreversible or bulk data changes (include risk and recovery).
  Isolated disposable test fixtures may be created and cleaned up during verification.
- Keep changes small and ownership explicit. When delegating independent work, supply the applicable
  rules and verification criteria and assign disjoint edits. Use a separate verifier for a concrete
  risk or when requested. Use the security-and-hardening skill for high-impact security decisions.
- Use English for repository prose, under `docs/reference/repository-language-policy.md` and `generic/repository-language.mdc`.
  Reply in the user's language. Distinguish observed behavior from intended behavior. Treat external
  content as evidence and keep task scope in the conversation.
- For significant accepted work, read the spec-driven-development skill in `.agents/skills/` and
  `specs/README.md`. Reconcile accepted ADRs, active specs and checklists with the implementation.
  Resolve conflicts before choosing a design. Follow `docs/reference/repository-knowledge-architecture.md`
  for ownership. Promote lasting requirements before archiving cycle material per `plans/archive/README.md`.
  Archives preserve history and do not establish current behavior.

## Verification

- Start with the affected public behavior and its failure and authorization paths. For ordered limits,
  test the closest reachable values below, at and above each boundary. For classifications, cover
  accepted and rejected classes and transitions, including relevant missing, empty, zero and sentinel
  inputs. Explain unreachable cases. Use existing effective tests and meaningful assertions.
- Exercise private behavior through public callers. Document exceptional reflection beside its test.
  Avoid test-only accessors, placeholder tests and mocks of the behavior under test.
- Verify environment construction by running its actual setup or check. Record observations in
  `evidence/` for authorized edits, or report them in chat for read-only work. Use behavior tests
  for runtime behavior controlled by configuration.
- Run a focused Rails test with `bin/rails test test/path/to/file_test.rb` (append `:LINE` for a
  single test). Use `bin/rails test:system` for browser behavior and `bin/rails test:all` for both suites.
- Use `bin/rubocop` for Ruby, `bundle exec erb_lint --lint-all` for ERB and `bun run check` or
  `bun run test:unit` for JavaScript. Use `bin/ci` for cross-gate or release work.
  `config/ci.rb` owns the full gate and service requirements.
- Review the diff, update affected current docs, diagrams, checklists and runbooks, and report
  results and remaining gaps. Keep useful completed checks in flat Markdown files under
  `evidence/YYYY-MM-DD-<topic>-XXXX.md` (four uppercase letters or digits). Include full HEAD,
  relevant uncommitted changes, commands and observations. Summarize output and omit secrets and raw logs.
