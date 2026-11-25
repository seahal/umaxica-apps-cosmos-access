# Avatar Selection and the OIDC Subject (2026-11-20)

Owner: Access (`visa`) with Governance (identity data). Status: open; the owner is still considering
the design (2026-11-20). Related: OpenID Connect Core 3.1.2.1 (`prompt=select_account`),
[`adr/standards-only-op-and-library-based-rps.md`](../../adr/standards-only-op-and-library-based-rps.md).

## Problem

An Identity holds every authentication mechanism and can have several avatars (organisations or
personas). Nothing decides today which avatar an RP receives or how the user switches between them,
and Visa does not support `prompt=select_account`. Whatever is chosen, the OP must be able to trace
an avatar back to its Identity, organisation and persona.

## Options for the subject

| Option | `sub` sent to RPs | What the RP sees                                                                     | How the OP traces back                    |
| ------ | ----------------- | ------------------------------------------------------------------------------------ | ----------------------------------------- |
| A      | one per avatar    | each avatar is a different user; avatars of one person cannot be linked by the RP    | Visa keeps the avatar-to-Identity mapping |
| B      | the Identity      | one user; the chosen avatar arrives as an additional claim (for example `avatar_id`) | direct                                    |

Both stay within OpenID Connect (additional claims are allowed). A protects the link between
personas from RPs; B lets RPs treat the person as one user.

## Where selection fits

In Visa between authentication and code issuance (the same slot as the consent check in
[`2026-11-20-visa-consent-screen.md`](2026-11-20-visa-consent-screen.md)): show the avatar list when
`prompt=select_account` is sent or the Identity has more than one avatar; with `prompt=none`, answer
`account_selection_required` when a choice is needed.

## To decide

Option A or B; which data Governance owns for avatars and what Access needs locally; whether Org
(operators) has avatars; the selection screen's wording and design (`DESIGN.md`).
