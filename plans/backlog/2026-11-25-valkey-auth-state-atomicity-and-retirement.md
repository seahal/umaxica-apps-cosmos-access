# Valkey Auth-State Non-Atomicity and Potential Valkey Retirement

Status (2026-11-25): backlog / problem statement and background. A full proposal for retiring
Valkey from this repository is needed before implementation.

## Background

This repository currently uses Valkey (`valkey-kvs`, `noeviction`) via `Valkey::AuthState` for
short-lived, one-time cross-surface state (`docs/architecture/valkey-auth-state-topology.md`):

- `app/services/valkey/auth_state/opaque_admission_store.rb` (`OpaqueAdmissionStore`): stores
  60-second TTL opaque codes exchanged between `visa` and `auth` for handoff, result delivery, and
  cancellation (`authentication_*`, `step_up_*`, `cancellation_handoff`, etc.), keyed by SHA-256
  digest with Lua-based CAS (`issued` -> `consumed`).
- `app/services/valkey/auth_state/sign_out_notice_store.rb` (`SignOutNoticeStore`): stores
  5-minute TTL one-time sign-out notice payloads with Lua-based `GETDEL`.

While individual Valkey operations are atomic via Lua scripts, `OpaqueAdmissionStore` is used
alongside PostgreSQL state in `app/services/base_auth_admission_coordinator.rb`.

## Problems

### 1. Non-Atomic Two-Store Coordination (PostgreSQL <-> Valkey)

State transitions span PostgreSQL and Valkey without a distributed transaction:

- **`issue_result!`** (`app/services/base_auth_admission_coordinator.rb`): commits
  `result_generation` and `result_digest` to PostgreSQL first
  (`prepare_result_delivery_with_curfew`), then writes the code to Valkey (`store.issue!`). A
  Valkey failure or timeout after DB commit leaves the DB advanced without a corresponding Valkey
  entry.
- **`prepare_cancellation!` / `commit_cancellation!`**: writes to Valkey before acquiring the
  PostgreSQL row lock and committing the binding. If the DB commit fails, an orphan key remains in
  Valkey until TTL expiry (fail-closed, but still non-atomic).
- **Consume-then-DB-update**: consuming an opaque code in Valkey (`issued` -> `consumed`) before a
  PostgreSQL update succeeds cannot be rolled back atomically, requiring compensating logic such
  as `RESTORE_REFERENCE_SCRIPT` or forcing the user to restart the flow.

### 2. Dual-Store State Duplication

PostgreSQL already holds the authoritative transaction and admission binding records. Keeping a
second transient state store in Valkey duplicates lifecycle tracking and adds compensation
complexity.

### 3. Coupling Blocker for `auth` / `visa` Separation

Sharing `valkey-kvs` between `auth` and `visa` couples the two surfaces at the infrastructure
layer, blocking independent deployment and data-store isolation
(`plans/backlog/2026-11-25-auth-visa-full-separation.md`).

### 4. Direction: Keep Valkey for Rate Limiting Only; Retire Other General-Purpose Valkey Uses

Because `Valkey::AuthState` introduces cross-store atomicity risks and surface coupling, the
intended direction for the follow-up proposal is:

- **Keep**: Valkey for rate limiting only.
- **Retire**: all other general-purpose / freely usable Valkey uses in this repository, including:
  - `Valkey::AuthState` (`OpaqueAdmissionStore`, `SignOutNoticeStore`) -> replace with PostgreSQL
    single-store transactions and/or signed tokens with receiver-side replay protection.
  - Other non-rate-limit Valkey uses (such as `Rails.cache` on `valkey-cache` and Coverband on
    compatibility `valkey`) -> inventory and retire or replace so Valkey is not used as a general
    application state/cache store.

## Related Backlog

- `plans/backlog/2026-11-25-auth-visa-full-separation.md`
- `plans/backlog/2026-11-25-auth-ceremony-dedicated-database.md`
