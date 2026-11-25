# Base App switch before social callback acceptance

Status: verified

The owner approved restoring the pre-split Google and Apple Back and Switch boundary for
Base App. The OP keeps the same PAR and the atomic Auth admission replacement from D06.

- AC-1: Either provider can be opened from either App selection page. Before a callback is
  accepted, Back followed by Switch opens the other selection under the same authorization.
- AC-2: A verified callback and Switch serialize on the same authorization, admission binding,
  and ceremony. After Switch wins, the old callback cannot store a registration candidate,
  record authentication evidence, or overwrite the browser's newer session. After the callback
  wins, Switch refuses without replacing the admission.
- AC-3: Existing provider verification, one-time callback state and other method progress guards
  remain enforced. Separate provider-cancellation and provider-restart behavior is outside this
  change. Org and Governance are outside scope.

Use controller tests for both orders, including an already dispatched callback and a stale
handoff issued before the callback committed. Use Chromium to verify the App selection flow
against the development services. Record provider-side checks separately from local tests.

Verification: [development Chromium and Access tests](../../evidence/2026-11-22-app-social-callback-switch-U4M7.md).
