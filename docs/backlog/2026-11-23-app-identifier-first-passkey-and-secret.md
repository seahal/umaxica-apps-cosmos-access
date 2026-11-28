# Select the APP account before passkey or secret sign-in

Status: Required by the owner on 2026-11-25; not yet implemented. Owner: Access APP sign-in, with
the authoritative contact and credential record owner for API changes.

## Owner decision (2026-11-25)

This item is mandatory, not optional. Every APP sign-in method that proves possession of a passkey
or a Secret must take the identifier (email address or telephone number) first and pin the account
before the proof is accepted. This applies to the passkey page and to every route or screen named
"secret". Reason: without a pinned account, an attacker can try one Secret or one proof against many
accounts (reverse brute force), and per-account limits never trigger. No sign-in path may accept a
passkey or Secret without a prior identifier.

The [identifier-first ADR](../../adr/passkey-identifier-first-sign-in.md) requires an effective
email or telephone binding to select the account before a passkey challenge. The
[direct sign-in authenticator](../../app/services/client_auth_passkey_authenticator.rb) currently
derives the subject from the returned credential. The
[secret form](../../app/views/auth/app/sign/in/secrets/new.html.erb) accepts an untyped identifier.
This item covers ordinary APP sign-in.

## Implementation proposal

1. Share an APP ERB partial and Form Object between the two entry pages. Use a labelled radio group
   for email or telephone and a labelled field for the selected value. Submit exactly one supported
   kind and one value by POST. Validate using the selected kind only. Use the same kind and
   authoritative normalization for resolution and identifier rate limits. Keep credential input,
   verification, and method-specific admission controls in the owning flow.
2. Resolve only the selected contact table through its owner. Require one effective, verified
   registration for an eligible APP account. Secret verification must check credentials belonging to
   that account. Sign-in reads contact registrations. Creation, replacement and release stay with
   their existing writers.
3. Before issuing a passkey challenge, bind the selected APP subject, contact kind and immutable
   registration instance to the server-side admitted ceremony. If rows can be reactivated or
   reassigned, use an owner-issued generation that changes at every new registration. Keep raw
   identifiers out of URLs, browser-carried ceremony state and diagnostics. Preserve account and
   credential non-disclosure, including indistinguishable challenge responses for syntactically
   valid unknown or inactive contacts.
4. Require the verified passkey owner to match the pinned subject. Preserve challenge consumption,
   origin, user verification, user handle and credential checks. Require the original registration
   instance to remain effective for the same owner when accepting the proof. Never re-resolve the
   submitted destination to a successor.
5. Before implementation, identify the actual contact lifecycle writer, credential commit owner and
   transaction boundary. Specify how release/replacement and final acceptance serialize on the same
   authoritative registration. If they share a database, coordinate the writers inside a short final
   transaction. Across services, require an owner-side conditional acceptance, bound to this
   ceremony and proof, with replay-safe consumption and retry semantics. An Access-side status read
   followed by an independent success write leaves a race. Do not hold a database lock while the
   authenticator awaits user interaction. An owner refusal or unavailable authority must preclude
   successful sign-in.

## Acceptance

- Exercise both radio choices through both public entry pages. Reject missing/unknown kinds, empty
  values and kind/value mismatches. Verify matching secrets succeed and another account's secret
  fails. Preserve existing throttling and anti-automation controls.
- For each contact kind, a valid passkey owned by A succeeds when A was selected. B's valid passkey,
  absent selection, and a proof from another ceremony fail. Unknown, unverified and released
  registrations yield no successful authentication and disclose no account existence.
- Interleave release with completion using controlled synchronization. Release committed first
  prevents proof acceptance and sign-in. Acceptance committed first may complete. Re-registering the
  same destination to A or B after release never revives the old ceremony. Replacing an unrelated
  contact leaves the selected registration usable.
- Verify stale, failed, replayed and concurrently submitted proofs cannot produce a second
  acceptance or a successful handoff from a refused ceremony. Cover retries after an ambiguous owner
  response. Use disposable registrations and verify final outcomes at the public sign-in boundary.
