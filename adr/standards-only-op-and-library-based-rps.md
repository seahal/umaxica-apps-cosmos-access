# Visa Is a Standards-Only OP; RPs Integrate Through OIDC Libraries

## Status

Accepted (owner, 2026-11-20). Direction for all further OP and RP work. It changes no code by
itself; the first implementation step is
[`plans/2026-11-20-fapi-conformance-work-orders.md`](../plans/2026-11-20-fapi-conformance-work-orders.md).

## Context

After the Cosmos split, Access (Auth and Visa) and Governance live in separate repositories and
databases, and authentication and authorization data are separated. More first-party RPs are
expected (Edit, Palm, Warp, Core and others, plus Press and Sphere cells). A static review on
2026-11-20
([`plans/2026-11-20-fapi-oidc-conformance-gap-review.md`](../plans/2026-11-20-fapi-oidc-conformance-gap-review.md))
found that Visa and Base RP would fail FAPI 2.0 certification, partly because of Umaxica-specific
protocol details (a custom client-assertion `typ` claim, hard-coded OP endpoints, a non-PAR entry,
Bearer fallbacks). Each RP also carried its own copy of OP integration code, and those copies had
drifted (Base uses DPoP; Press and Sphere do not).

No Ruby OIDC client library supports FAPI 2.0 (PAR, DPoP, `private_key_jwt` together) today. The
JavaScript library `openid-client` (panva, OpenID certified, v6) does, and is already used by
`umaxica-apps-mock-oidc`.

## Decision

1. **Visa is a standards-only OP.** Its contract with RPs is exactly OAuth 2.0, FAPI 2.0 Security
   Profile Final and OpenID Connect 1.0 (Core, Discovery, RP-Initiated Logout, Back-Channel Logout)
   and the RFCs they reference. Visa aims to pass the OpenID Foundation certification for FAPI 2.0
   (OP, OpenID Connect variant, `private_key_jwt` + DPoP) and the matching OIDC profiles.
2. **RPs need nothing non-standard.** Anything an RP must use to sign in, refresh, step up or sign
   out is in those standards. Existing Umaxica-specific mechanisms that certification would refuse
   are removed first; others are removed or re-exposed as ordinary OAuth-protected APIs over time.
   New non-standard protocol details are not added.
3. **RPs integrate through OIDC libraries and are loosely coupled.** Any RP, in any language, can
   integrate with a standard library (Ruby gem, npm, pip, ...). Access and Governance remain
   independent of each RP; adding an RP needs a client registration, not code in Access.
4. **`umaxica-apps-mock-oidc` is the reference RP.** It uses `openid-client` against Visa and is run
   continuously to show that a certified third-party library can sign in, refresh and sign out. A
   failure there is treated as Visa leaving the standard until shown otherwise.
5. **Ruby support is built as an extension of an existing gem and offered upstream.** PAR, DPoP and
   `private_key_jwt` for Ruby are added as an add-on to the established Ruby OIDC/OAuth gems
   (starting from `openid_connect` / `rack-oauth2`), verified against `openid-client` behaviour and
   the conformance suite's RP plans, and proposed upstream once stable. Umaxica-specific behaviour
   does not go into that gem. Until then, first-party Ruby RPs share one implementation
   ([`docs/backlog/2026-11-20-shared-fapi-rp-client.md`](../docs/backlog/2026-11-20-shared-fapi-rp-client.md))
   instead of per-RP copies.
6. **Visa tokens stay on the RP server.** Browsers and native apps act only as user agents and
   receive the RP's own device-bound session credential, never Visa tokens; no public clients are
   used (owner decisions of 2026-11-20 in the gap review).
7. **Final proof is the conformance suite.** Passing with `openid-client` is necessary but not
   sufficient: the OpenID conformance suite also checks refusal of malformed responses.
   Certification runs happen on a staging environment (to be defined by the owner).

## Consequences

- Protocol work on Visa is judged against the specifications first, then against `openid-client`,
  then against the conformance suite.
- RP onboarding becomes configuration plus a library, which keeps Access and Governance unaffected
  by RP growth.
- Some existing first-party conveniences (Jump-mediated redirects, `ri`/`lx` parameters, custom APIs
  such as revocation commands and sensitive admissions) must be reviewed: each is either removed
  from what RPs depend on, shown to be transparent to standard libraries, or re-exposed as a
  standard OAuth-protected API.
- A Ruby add-on gem is maintained by Umaxica until upstream accepts it.

## Not decided here

Availability and SLO work (running Access redundantly, removing Visa's per-sign-in dependency on
Governance, database high availability) is a later step. The owner's stated aim is to shift the goal
toward safety and SLO; the design is still being considered.

## Transitional mechanism: Visa `session_status` (owner, 2026-11-20)

Visa exposes `POST /oidc/session_status` (App and Org,
`app/controllers/visa/session_statuses_controller.rb`, commit `a938838d3`), authenticated with
`private_key_jwt`. Base (Governance) queries it to learn whether the Visa root behind a Base session
is still active, because Back-Channel Logout delivery was deferred. It is not part of any standard,
so it conflicts with decision 2, and Base currently requires a fresh status before committing a
sign-in (Governance `5eb667a35`, `121c1828c`), which would stop Base from completing a sign-in
against the conformance suite's OP.

Decision:

1. Keep `session_status` only as a bounded transition for first-party RPs. No new RP adopts it.
2. Base must not require it to commit a sign-in. A sign-in is committed from the standard
   authorization code exchange and ID Token validation alone. `session_status` may still be used
   after sign-in for periodic rechecks.
3. When Visa cannot be reached, Base keeps an established session usable only until the bounded
   deadline it already holds (no longer than the Visa access JWT lifetime, about five minutes plus
   30 seconds), then requires re-authentication. A Visa outage never extends a session.
4. Replace it with periodic refresh (owner, 2026-11-20, superseding the earlier introspection plan):
   Base stores the refresh token server-side (encrypted, per realm, with the RP session) and
   periodically refreshes at Visa's token endpoint with `private_key_jwt` and DPoP. Success means
   the Visa root and grant are active; `invalid_grant` means they were stopped and ends that Base
   session; an unreachable Visa never extends the deadline. Introspection of stored access tokens
   was rejected because Visa access tokens expire after about five minutes. RFC 7662 introspection
   is not required; it was implemented in Access (`5875658e3`) before this decision and stays an
   optional endpoint, not on Base's required path, until the owner decides its fate. Details:
   `../umaxica-apps-cosmos-governance/plans/2026-11-20-periodic-refresh-instead-of-introspection.md`.
5. Exit condition: remove Base's liveness use of `session_status` once periodic refresh is live for
   App and Org. `session_status` stays only for logout outcome checks (cancelled, stopped, unknown)
   until that design is settled; remove it entirely when nothing uses it.

## D-25 revision for confidential OAuth refresh (2026-11-20)

OAuth refresh preserves the current refresh credential. The token endpoint requires
`private_key_jwt` and a fresh DPoP proof and binds the new Access Token to the proof key. A stopped
root or inactive grant yields `invalid_grant`. Visa browser-cookie refresh retains its existing
rotation and replay handling.

Base's authorization-code exchange still omits refresh tokens while Governance is being updated to
accept and store them. After that deployment, enable issuance and refresh for the two Base clients
together and verify both realms before switching periodic checks.

## Working principles (owner, 2026-11-20)

These state why the Cosmos split was made and how later work keeps it.

1. **Firm interfaces, loose coupling.** The split of Access and Governance into separate
   repositories and databases exists to make each interface firm and the components loosely coupled.
   Every new capability is first expressed through a standard interface (OAuth 2.0, FAPI 2.0, OpenID
   Connect and the RFCs they reference). A private mechanism is added only when no standard fits, is
   recorded as a bounded transition with an exit condition (as for `session_status`), and is never
   required of new RPs.
2. **Front-channel behaviour is proven in browsers.** Sign-up, sign-in and sign-out run on browser
   redirects, cookies and DBSC; DPoP is reserved for the RP-server-to-Visa leg that FAPI requires.
   That approach holds when it is given time and checked by QA. Any change to front-channel
   behaviour counts as done only after a browser check of the affected flows (phone, tablet and
   desktop widths where screens change), recorded in `evidence/`, in addition to automated tests.

## Related

- [`plans/2026-11-20-fapi-oidc-conformance-gap-review.md`](../plans/2026-11-20-fapi-oidc-conformance-gap-review.md)
- [`plans/2026-11-20-fapi-conformance-work-orders.md`](../plans/2026-11-20-fapi-conformance-work-orders.md)
- [`docs/backlog/2026-11-20-shared-fapi-rp-client.md`](../docs/backlog/2026-11-20-shared-fapi-rp-client.md)
- [`adr/first-party-sign-out-op-commit-and-backchannel-logout-for-separated-rp-stores.md`](first-party-sign-out-op-commit-and-backchannel-logout-for-separated-rp-stores.md)
