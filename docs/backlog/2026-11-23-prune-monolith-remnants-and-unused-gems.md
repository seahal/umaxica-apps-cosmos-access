# Prune Monolith Split Remnants, Unused `rp_*` Databases, Dead Code, and Unused Gems

Status: Open (recorded from read-only sustainability audit on 2026-11-23).
Owner: Access.
Baseline: `72009faeee9c67eb0c73d704cbfe77223377d6f9` plus working tree.
Related: [`2026-10-25-op-chain-runtime-role-removal.md`](2026-10-25-op-chain-runtime-role-removal.md), [`2026-10-25-i18n-unused-keys.md`](2026-10-25-i18n-unused-keys.md), [`2026-11-12-ci-static-checks-acceptance.md`](2026-11-12-ci-static-checks-acceptance.md), [`2026-11-13-unused-configuration-inventory.md`](2026-11-13-unused-configuration-inventory.md).

## Scope

Tracks the removal of non-OP monolith remnants (~14–15% of `app/` Ruby LOC, ~25–35% of `db/` tables/SQL, and 15+ unused runtime gems) that inflate attack surface, boot/CI time, schema maintenance, and audit noise.

> Note: Removing database tables, schemas, or migrations is destructive and requires explicit owner approval and a recovery plan before execution (`AGENTS.md`).

## Work completed in the 2026-11-23 cleanup

Removed the specifically verified dead concerns and their dead-only dependents/tests, the unused
telephone controller, session committer, local back-channel adapter, and two unused layout partials.
Also removed the retired Auth/Visa `.com` host families and the Governance push revocation receiver,
as tracked in the dated follow-up entries for those work orders. The APP and Org Governance
revocation receipt tables and models remain because the APP authorization-result finalizer reads
the APP receipt table. No database, migration, structure-file, credential, or gem changes were
made. Findings below that are not named in this completion note remain open.

## Findings

### 1. [Medium] Dead `rp_*` Databases & Unused Monolith Tables/Models (~25–35% of DB Surface)
- **Quantitative inventory**:
  - **9 `rp_*` DBs** (`rp_base_app`, `rp_core_app`, `rp_warp_app`, `rp_palm_app`, `rp_base_org`, `rp_core_org`, `rp_warp_org`, `rp_edit_org`, `rp_tech_org`): **87 tables**, **112 migrations**, **5,588 SQL lines**, **78 model files (2,254 LOC)** — **0 of 69 non-base models are referenced outside `app/models/`** in Access. They also account for 18 of 28 pools in `config/database.yml` (9 primary + 9 replica).
  - **`chronicle` DB**: 24 of 48 tables are non-Access product audit/timeline/preference tables (`*_document_audit*`, `*_document_behavior*`, `*_timeline_audit*`, `*_timeline_behavior*`, `com_preference_*`); 11 of 22 Chronicle models are unused outside `app/models/`.
  - **`occurrence` DB**: 39 of 52 models are unused outside `app/models/` (19 have 0 references anywhere in `app/`).
- **Required direction**: Coordinate with `2026-10-25-op-chain-runtime-role-removal.md` to confirm zero remaining Access ownership, obtain owner approval, and remove dead `rp_*` DB configs/schemas/migrations/models and non-Access Chronicle/Occurrence models.

### 2. [Medium] ~107 Unreferenced Ruby Files (~5,800+ LOC), Dormant Routes, and Leftover Views/Locales
- **21 unused concerns (1,605 LOC)** with 0 production references in `app/`, `lib/`, `config/`:
  - Notable examples: `social_callback_guard.rb` (446L — also contains dormant OAuth state-fixation and unstructured logging patterns), `sign_up_contact_otp_controller_support.rb` (128L), `passkey_ceremony_context.rb` (127L), `redirects_signed_target_support.rb` (119L — dormant `session_nonce` fail-open and raw `request_path` logging), `auth_step_up_ceremony_context.rb` (93L), `sign_entry_availability_enforcement.rb` (91L), `base_fapi_authorization_response.rb` (90L — stale `set_root_cookies!` copy), `social_omniauth_callback_flow.rb` (80L), `sign_in_welcome_gate.rb` (59L), `sign_up_flow_entry.rb` (54L), `core_rp_bridge.rb` (50L).
- **86+ unreferenced non-model/non-controller files (~4,200+ LOC)** across `app/services` (19/91, 1,522L: `sign_up_state_machine.rb`, `sign_up_cycle_locator.rb`, `sign_secret_verify.rb`, `sign_in_sequence_carrier.rb`, etc.), `app/values` (14/131, 823L), `app/operations` (8/40, 388L: incl. `authentication_session_committer.rb`), `app/queries` (2/3, 374L), `app/lib` (8/26, 372L: incl. `outbound_http/local_back_channel.rb`), `app/policies` (25/32, 242L), `app/errors` (17/24, 218L), `app/resolvers` (4/16, 178L), `app/validators` (3/3, 97L), `app/consumers` (1/1, 45L), `app/notifiers` (1/6, 18L), `app/forms` (1/1, 16L), plus dead `app/controllers/auth/app/sign/up/telephones_controller.rb` (20L).
- **38 `unavailable_ceremonies` routes** (`config/routes/auth.rb`: 35; `config/routes/visa.rb`: 3): review which legacy paths must keep explicit 503 tombstones vs can be retired.
- **View/directory/locale remnants**: 17 empty directory shells under `src/`; 4 unused partials (`app/views/layouts/shared/_flash_messages.html.erb`, `_cloudflare_turnstile_api.html.erb`, `_copyright.erb`, `shared/ui/_presentation_labels.html.erb`); monolith/debug locale keys in `config/locales/{en,ja}.yml` (`hello: "Hello world 2"`, `reproduce_issue.*`, `test.*`, `test_data.*`, `seed.roles.*`).

### 3. [Medium] Unused and Unresolved Production Gems in `Gemfile`
- **Locations**: `Gemfile`, `Gemfile.lock`
- **Removed from `Gemfile`**: `rack-cors`, `counter_culture`, `mobility`, `money-rails`, `pg_search`, `rails-pg-extras`, `web-push`, `store_attribute`, `store_model`, `stripe`, `mcp`, `rubydex`, and `svix`. The CORS initializer contained only commented-out middleware configuration and was deleted.
- **Test-only dependency**: `ostruct` is used only by tests and was moved to `group :test`.
- **Retained with `require: false`**: `jbuilder` and `rotp`. No `.jbuilder` templates exist; the owner keeps `jbuilder` for possible future use, and future Jbuilder templates must explicitly load the gem. `rotp` is in use: `app/models/client_first_totp_enrollment.rb` calls it (re-checked 2026-12-02).
- **Retained by owner decision (2026-12-02)**: `aws-sdk-kms` has no current call site, but the owner plans to use it.
- **Removed on 2026-12-02**: `sorbet-runtime` (no `T::Sig` or other runtime use; only `# typed:` comments), and the unreferenced tools `tapioca`, `active_record_doctor`, `mutant-minitest`, `yard`, `memory_profiler`, `ruby-prof`, `derailed_benchmarks`, `minitest-reporters` and `rack-livereload` (`rails_live_reload` provides live reload). `Gemfile.lock` was regenerated with `bundle install`.
- **Deferred pending contract or behavior reconciliation**: `pagy` has no current code use, but the accepted pagination ADR still selects it for the publishing API; `marginalia` automatically annotates SQL while Rails query-log tags are also configured; `rqrcode` appears in older TOTP setup documentation although the current enrollment routes are unavailable; and `json-canonicalization` appears in the ChainSeal design document although no implementation exists.
- **Lockfile follow-up**: The 2026-11-23 cleanup did not alter `Gemfile.lock`; the 2026-12-02 removal regenerated it.
- **Impact**: Removed unused direct dependencies reduce supply-chain exposure and bundle size. The four deferred gems require their documented contract or behavior to be reconciled before removal.

## Acceptance Criteria

- Verified dead concerns/services/values/policies/views/empty `src/` directories and their dead-code-only tests are deleted without breaking any live OP flow.
- Unused production gems are verified and removed from `Gemfile`/`Gemfile.lock` with full test/CI verification.
- Owner-approved removal plan is executed for unused `rp_*` databases/models and obsolete `unavailable_ceremonies` routes, reducing dev/test DB pool count and CI clone time.
