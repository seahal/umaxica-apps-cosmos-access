# Inertia history and page props — superseded for Access

Status: superseded on 2026-11-23 by
[`adr/cosmos-identity-without-inertia.md`](../../adr/cosmos-identity-without-inertia.md) and the
Access removal record at
[`docs/backlog/2026-11-19-remove-inertia-rails.md`](../backlog/2026-11-19-remove-inertia-rails.md).
This file preserves the security analysis that led to the removal; its Inertia-specific controls do
not describe current Access behavior.

Access no longer sends Inertia page objects or props to the browser. Visa App and Org application
layouts disable Turbo page snapshots with `turbo-cache-control=no-cache`; their authority
controllers apply `Cache-Control: no-store`. Logout confirmation and session-resolution forms opt
out of Turbo submissions. Completion and refusal responses remain server-rendered plain responses,
and stale completion capabilities fail closed. These controls are covered by the Visa logout,
layout, session-isolation, and static frontend-invariant tests.

External relying-party pages and browser history remain owned by their respective repositories.
