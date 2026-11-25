# App toggle and fresh Base admission

Archive note: closed and archived on 2026-11-23 (implemented, browser-verified, and succeeded by same-parent Visa switch).

Status: Implemented with owner-approved transport and storage. Live browser recheck passed in Chromium. Source: App sign-flow gap work order, item 3 and D06.

The legacy Auth Switch controller cancels its first-page ceremony and sends an encrypted handoff to
Visa. The legacy Visa receiver issues a fresh Auth admission under the same Visa authorization
transaction. D06 requires the toggle to pass through Base. Governance, now the Base RP, has no
receiver for that handoff and cannot consume Access's private ceremony state.

Where should the current Base RP accept and verify the Auth/Visa toggle signal and create the fresh
authorization attempt? Specify how the original browser-bound attempt is cancelled and how the
destination and return target survive a fresh PAR. Enforce an initial-page-only transition and
refuse sign-up when `prompt=login`. The approved paths are `/sign/toggle` and `/oidc/toggle`, with
no aliases when the full flow can ship.

## Implementation for owner review

Implemented in Access `bf017d5cc` and Governance `a77586e5a`. The Auth selection form posts to
`/sign/toggle` with Rails CSRF protection. Visa validates the old Auth handoff and browser binding
at `/oidc/toggle` and returns the browser to Base's existing `GET /sign`. Only the user's next POST
starts a fresh authenticated PAR with a short-lived, single-use reference bound to the old attempt.
Visa chooses the entry intent. Return targets remain bound to the old RP attempt.

Toggle is allowed only on the initial selection screen. Auth refuses after a credential method or
registration has begun, when the admission or browser proof is stale, and when `prompt=login` would
switch to sign-up. Visa rejects expired or replayed references. The old switch URLs are retired.
Registration completion uses its separate terminal transition.

## Regression check (2026-11-21)

Access `3cf651657a1ead73d0f510216f37ef507b66149d` passed four tests and 29
assertions across the Auth and Visa toggle controllers and Auth cancellation.
Governance `83971a8ee8f389f47f299f5783199b9dce614d27` passed 14 tests and
177 assertions in Base browser entry and login start. The Base cases verify
the original slot and return target, a form POST to start the successor,
and refusal of a duplicate start or mismatched previous state.

Both runs used the local test databases and worktrees with unrelated edits.
The tests verify each project's boundary. A live browser run across Auth,
Visa and Base is still required to verify the combined transition.

## Live browser recheck

The earlier development log contained seven Base `GET /sign` responses with
`Login toggle is unavailable`. Five reached the active attempt lookup. The
earlier log did not identify the failed guard. Governance `75d4fe866` added
the structured event `base.sign.toggle_refused` with only a reason code.
The no-cookie integration case emitted `missing_slot`. A current browser
refusal with that diagnostic has yet to be observed.

Access `4816b456141404562d4692246d4c4fc4c80986ba` passed 41 tests and 659
assertions for Auth and Visa toggle controllers, PAR issuance and PAR
consumption. This run used the local Access test databases and the working
tree with unrelated edits.

In a signed-out development browser, begin at Base App `/sign`, choose
Continue, and use the switch on the first Auth selection page. Verify the
return to Base and that choosing Continue creates a fresh PAR and reaches
the selected Auth screen. Run each direction using a fresh attempt. For any
unexpected 400, record the Base reason code and HTTP stage only. Keep cookie
values, authorization state, references and query strings out of the record.
Keep the item open until both directions have been observed.

## Chromium acceptance (2026-11-21)

A signed-out headless Chromium context using Access's pinned Playwright
browser exercised the development hosts in both directions. The local
checkouts were Access `e2fa751de` and Governance `42c94f325` with
unrelated changes. Each Auth toggle POST and Visa toggle GET returned
303. Base followed a 302 and returned its sign form with 200. Its next
user-initiated form POST returned 303, Visa authorization returned 303,
and the requested Auth selection screen returned 200. The browser
observed three distinct PAR references across the initial sign-in and
the two successor attempts. Reference values and query strings were
excluded from the output. This check ended on the selection screen.

After a second live round trip in Chromium, two Back operations sent
fresh GETs. The first reached the consumed Base toggle entry and
returned 400 with no switch form. The second reached the stale Auth
App sign-up entry and returned 400 with the standard refusal text and
no switch form. The browser trace showed no authorization or callback
replay during either Back operation. This covers toggle history, not
the history of a completed credential or a second browser tab.

Repeating Back twice and then Forward twice in a fresh Chromium context
returned first to the consumed Base entry (400) and then to the current
Auth App sign-in (200). The current sign-in had its switch form. The
stale Auth sign-up had shown the refusal with no form, and neither Back
nor Forward replayed authorization or the RP callback.

## Same-parent switch amendment (2026-11-22)

The earlier Base relay is superseded by the accepted App switch amendment.
Auth authorizes the handoff and Visa atomically replaces the Auth child
without changing the RP authorization. The next Auth selection follows
the existing admission path. No additional PAR or Base interaction is
needed to switch. An exact same-browser retry can reach the already issued
successor only while its reference remains live and unconsumed.
