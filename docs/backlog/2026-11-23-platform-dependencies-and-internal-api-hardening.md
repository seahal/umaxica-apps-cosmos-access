# Platform Dependency Stabilization & Internal Rails / Gem API Isolation

Status: Open (recorded from read-only sustainability audit on 2026-11-23).
Owner: Access.
Baseline: `72009faeee9c67eb0c73d704cbfe77223377d6f9` plus working tree.
Related: [`2026-11-22-security-audit-git-pinned-gem-audit-blind-spot.md`](2026-11-22-security-audit-git-pinned-gem-audit-blind-spot.md), [`2026-10-26-connection-class-for-self-internal-api.md`](2026-10-26-connection-class-for-self-internal-api.md).

## Scope

Addresses upgrade fragility caused by pre-release/git-pinned core dependencies, widespread direct calls to internal Rails APIs, private-ivar mutations on third-party gems, and out-of-band manual patch files.

## Findings

### 1. [High] Pre-Release Rails (`8.2.0.alpha`) & Floating Git Pins (`propshaft`, `flipper*`)
- **Locations**: `Gemfile`, `Gemfile.lock`
- **Details**:
  - `rails 8.2.0.alpha` pinned to commit `9ba8b1ed` (blocked on `omniauth-rails_csrf_protection` compatibility).
  - `propshaft` (`github: "rails/propshaft"`) has **no `ref:`/`tag:`/`branch:` constraint** in `Gemfile`.
  - `flipper`, `flipper-active_record`, and `flipper-ui` are pinned to `branch: "main"` (workaround for Rails `main` breaking `Arel::Table.new` in flipper 1.4.2).
- **Risk**: `bundler-audit` cannot reliably detect advisories on git-pinned/alpha gems, security backports cannot be consumed via normal `bundle update --conservative`, and accidental unpinned upgrades can introduce breaking changes.
- **Required direction**: Immediately pin `propshaft` and `flipper*` to explicit `ref:` SHAs as an interim guard, track upstream releases, and move back to released gem versions as soon as Rails 8.2 / Flipper / OmniAuth compatibility lands.

### 2. [High] Direct Calls to Internal Rails `:nodoc:` API (`connection_class_for_self`, 45 Call Sites) & Private Gem Internals
- **Locations**:
  - `connection_class_for_self`: 45 call sites across 16+ files in `app/` (controllers, concerns, models, jobs)
  - `lib/observability_span_scrubber.rb:28`: `span.instance_variable_set(:@attributes, scrubbed_attributes)` (mutating OpenTelemetry SDK internal ivar)
  - `lib/umaxica/valkey/connection.rb:59-60`: `@client.instance_variable_get(:@client)` and `:@@/@config` (reaching into `redis`/`redis-client` internals)
  - `config/initializers/pghero.rb:47`: `database.send(:connection_model)` + mutating `abstract_class = true`
  - `config/initializers/schema_migration_if_not_exists.rb`: prepending `ActiveRecord::SchemaMigration#create_table` and reading internal `@pool`
  - `config/initializers/runtime_role_route_guard.rb`: global prepend onto `ActionController::Base`/`API` (does not cover plain Rack engines like `Flipper::UI`, `Coverband`, `Rswag`)
  - `app/operations/authentication_session_committer.rb:21`: `@controller.send(:establish_signed_in_session!, ...)` (dead op; delete with dead-code pruning)
- **Required direction**: Consolidate all 45 `connection_class_for_self` call sites behind a single `ApplicationRecord.writing_connection_owner` helper (per `2026-10-26-connection-class-for-self-internal-api.md`), replace private-ivar hacks with supported public APIs (e.g., OTel `SpanProcessor#on_start`/`on_finish` attribute API or custom exporter wrapper, public `redis-client` config accessors), and document/guard any unavoidable initializer hooks.

### 3. [Medium] Manual Out-of-Band Fork Patch (`patches/database-consistency-explicit-restrict.patch`)
- **Locations**: `patches/database-consistency-explicit-restrict.patch` (26.5 KB), `patches/README.md:42-45`
- **Mechanism**: Requires manually patching an untracked/ignored `vendor/fork/database_consistency` checkout; fresh checkouts and CI cannot reproduce checker results automatically.
- **Required direction**: Upstream the patch or replace it with a clean, reproducible dependency/script checked into CI.

## Acceptance Criteria

- Every git-sourced gem in `Gemfile` carries an explicit `ref:` SHA until moved back to a released version.
- `connection_class_for_self` is encapsulated in one application helper with zero direct call sites elsewhere in `app/`.
- Zero `instance_variable_get`/`instance_variable_set` mutations against OpenTelemetry or `redis-client` internals remain.
- `database_consistency` runs reproducibly on a clean checkout without manual local fork patching.
