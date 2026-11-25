# Implement the Base App and Org sign-out contract

Work in cosmos-access (Visa) and cosmos-governance (Base). Read each AGENTS.md and inspect git
status before editing. In Access read the
[design](../docs/backlog/2026-11-20-visa-logout-screens.md),
[governing ADR](../adr/first-party-sign-out-op-commit-and-backchannel-logout-for-separated-rp-stores.md)
and [workstream gates](2026-11-20-visa-sign-out-handoff.md). Read the corresponding Governance ADR.
Use the current checkout and preserve unrelated staged, unstaged and design work.

1. Start with the open W2 mapping. Trace the registered launch, hint validation, confirm/cancel,
   stop transaction, receiver and completion routes for both realms. Compare the actual root,
   device, sid and local session keys. Report each missing check. Existing browser evidence for the
   old flow is a baseline only. Recheck W2 gates and implement eligible work in order.
2. At Visa bind pending to the verified operation and original root. Serialize user decisions.
   Implement the atomic stop result and the private authenticated result/status contract. Map the
   existing private endpoint first. If a new URL is needed, obtain owner approval before adding it.
3. At Base implement launch, single-use callback and bounded recheck using the design's return
   table. Preserve replacement logins even on reversed HTTP response delivery. Follow the W3/W4
   prerequisites for ID token hint storage, notifications and status enforcement. Report unresolved
   owner decisions before dependent changes. Keep notification delivery single-attempt and enforce
   the 300-second lease and 330-second hard bound, including Visa outages.
4. Add focused integration and concurrency tests in both realms for AC1–AC4 and R1–R4. Check the
   actual redirect destination, cookie headers, subsequent protected GET/write, terminal database
   state and delivery count. Exercise the browser cancel, stop and two-tab cases in development.
   Report any missing browser, network-failure or failover evidence explicitly.
5. Run the relevant Rails suites in both repositories. Record commands, counts and observed outcomes
   without tokens, state, sid, hints, cookies or personal data. Commit verified work locally by
   explicit path. Do not push. Report commits by repo, passing and pending cases, remaining gates
   and the next concrete verification. Do not claim protocol certification.
