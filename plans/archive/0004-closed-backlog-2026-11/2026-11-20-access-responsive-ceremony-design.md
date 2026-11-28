# Access: Minimal Responsive Ceremony Design (2026-11-20)

Archival note: superseded on 2026-11-27 by `docs/backlog/2026-11-27-access-ceremony-design.md`.

Owner: Access (`auth`, `visa`). Status: direction decided (owner, 2026-11-20), design not started.
The layout and color theme rules are now in `DESIGN.md` (Visual Baseline, Color Theme; owner,
2026-11-20). Themes follow `prefers-color-scheme` with no switcher. The Cosmos RP ceremony pages
(governance, then press and sphere) adopt this baseline after the mockup is approved.

## Decision

After the move from Inertia to ERB, the remaining problem is the design. Access screens, starting
with sign-up, become as simple as a large identity provider's sign-in page: one card, one task, one
field group, one primary action. The owner showed the Google account sign-in page at phone, tablet
and desktop widths as the reference for structure and density only. No Google branding, colors,
wording or assets are copied.

## What the reference shows

- Card content, top to bottom: service mark, large title, one-sentence description, the field(s), a
  small text link under the field, an optional short note, then one row with a secondary text link
  on the left and the primary button on the right. Nothing else.
- Under the card, outside it: language selector on the left; help, privacy and terms on the right.
- Floating-label text field: the label sits inside the empty field and moves onto the border when
  focused or filled; the focused border is the accent color.
- Primary button is a filled pill; every secondary action is a text link, never a second filled
  button.

## Three layouts from one stylesheet

| Width                      | Layout                                                                                                                                                                  |
| -------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Phone (< 600px)            | No card. Content fills the screen with the 16px gutter, starting at the top. Footer pinned to the bottom of the viewport when content is short.                         |
| Tablet (600px to < 1024px) | Card about 28rem wide with large corner radius, centered horizontally and vertically; footer under the card at card width.                                              |
| Desktop (>= 1024px)        | Wide card (about 64rem) split into two columns: mark, title and description on the left; field, links and action row on the right. Footer under the card at card width. |

The same ERB markup serves all three; only CSS changes the arrangement. No device detection.

## Rules carried over

- Single centered layout without site chrome
  ([`2026-11-10-access-centered-ceremony-layout.md`](2026-11-10-access-centered-ceremony-layout.md)).
  Footer links open in a new window. The logo is not a link.
- Shared parts and one stylesheet
  ([`2026-11-20-access-shared-view-parts.md`](2026-11-20-access-shared-view-parts.md)); the
  floating-label field, pill button, action row and footer are among those parts.
- Cancel stays a text link and asks for confirmation in a popover (same item).
- 48px minimum touch targets, 16px minimum input font, visible focus ring, light and dark themes
  from `prefers-color-scheme`, no hover-only interaction, keyboard guidance in `DESIGN.md`.
- Google and Apple buttons follow `docs/reference/third-party-sign-in-button-requirements.md`; on
  sign-up they sit under the action row behind an "or" divider.

## Decisions from the first mockup review (owner, 2026-11-20)

- Apply the published Apple Human Interface Guidelines principles (hierarchy, harmony, consistency):
  system font stack, bold large title, inset grouped list for method choices, semantic color tokens
  for light and dark, controls of at least 44pt, alert-style cancel confirmation. Principles only;
  no Apple assets or branding.
- Sign-up / sign-in switching sits directly under the title as a two-segment control built from two
  ordinary links (the current one marked `aria-current="page"`). It must be visible before the user
  picks a method, because choosing the wrong side is the accident to avoid. The bottom of the card
  keeps only the cancel link. Routes and controllers do not change.
- Footer copyright reads `© YYYY UMAXICA` with the current year.

## No language selector (owner, 2026-11-20)

Unlike the reference, the footer has no language selector, keeping the rule in
[`2026-11-10-access-centered-ceremony-layout.md`](2026-11-10-access-centered-ceremony-layout.md).
The locale comes from the browser (`Accept-Language`) or the relying party's `ui_locales`.

## Scope (owner, 2026-11-20)

Appearance only. The existing screens, flows, routes and controllers stay as they are; the separate
sign-in and sign-up screens keep their current method lists and get the new layout.

## Open questions

- Accent color and service mark for Umaxica.
- Which screen first: sign-up (owner's request) is the proposed pilot; the shared parts it needs
  then carry the other screens.

## Next step

Build a static mockup of the sign-up screen at the three widths for owner review before touching
ERB.
