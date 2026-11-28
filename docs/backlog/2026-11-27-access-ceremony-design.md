# Access: Phone-First Ceremony Design (2026-11-27)

Owner: Access (`auth`, `visa`). Status: new design proposal (owner, 2026-11-27), mockup not started.
Appearance follows `DESIGN.md`. This item replaces
`docs/backlog/2026-11-10-access-centered-ceremony-layout.md` and
`docs/backlog/2026-11-20-access-responsive-ceremony-design.md` (archived in
`plans/archive/0004-closed-backlog-2026-11/`); their decisions that still hold are carried below.

## Decision (owner, 2026-11-27)

Start the Access ceremony design again from the phone layout. The first screens are
`auth.umaxica.app/sign/in` and `auth.umaxica.app/sign/up`.

- The phone layout is the design. The ceremony column is designed once at phone width and keeps the
  same order, grouping and spacing on tablet and desktop; wider screens never regroup it into
  columns. The two-column desktop card from the 2026-11-20 item is dropped.
- Desktop places the ceremony column (the "island") in the right half of the screen, with the GitHub
  sign-in page as a structural reference only (no GitHub branding, colors, wording or assets). The
  left half is free for supporting material; its content is still to be decided.
- The same markup serves every width; only CSS changes, with no device detection.

| Width                         | Arrangement                                                                     |
| ----------------------------- | ------------------------------------------------------------------------------- |
| Phone, below 600px            | The column fills the screen with a 16px side gutter and starts at the top.      |
| Tablet, 600px to below 1024px | The same column, about 28rem wide, centered; the space around it is background. |
| Desktop, 1024px and above     | The same column, about 28rem wide, right-aligned in the right half.             |

## Decisions from the first review (owner, 2026-11-27)

- **No graphic mark.** The square service mark broke the responsive layout. It is replaced by a
  text-only `UMAXICA` wordmark in a fixed-height bar (56px) above the island, left-aligned with the
  island's left edge on every width. It is not a link.
- **The eye line does not move between links.** Moving from one screen to another (sign-in, sign-up
  and the steps after them) must not change where things sit. The island has a fixed top offset and
  a fixed left edge per width and is never centered vertically. Its header (tabs, title, description
  of at most two lines) has a fixed height, so the tabs, the title and the first control start at
  the same position on every screen. Differences in content only extend the island downward.
- **Sign-up / sign-in switch as tabs.** The two links become underline tabs instead of a segmented
  control. They are still two ordinary links with `aria-current="page"`.
- **Cancel dialog redesigned.** The centered alert with two split buttons (too close to Apple's
  style) is replaced: the dialog opens exactly where the island starts, at the island's width,
  left-aligned, with a red left edge; "続ける" is a text link on the left and "やめる" a filled red
  button on the right, matching the action-row rule. Still an HTML `popover` with no script.
- **Softer light theme; dark theme unchanged.** Light mode had too much contrast: body text, borders
  and the canvas are lighter (muted text stays at least 4.5:1 on white). Method rows use a quiet
  filled background instead of strong borders; third-party buttons use the same corner radius.
- **Cancel link centered** under the card content.
- **Phone: footer at the very bottom.** Below 600px the wordmark bar stays at the top and the footer
  moves to the end of the page. It follows the content: when the content is taller than the screen,
  the user scrolls down to reach it; when it is shorter, the footer sits at the bottom of the
  viewport. (A bottom wordmark bar was tried the same day and withdrawn.)
- **Footer alignment.** The copyright line is left-aligned; help, privacy and terms are
  right-aligned on the same row, across the island's width.
- **Revision after implementation (owner, 2026-11-27).** Desktop follows the GitHub sign-up page's
  split: a full-height dark panel on the left half and the ceremony column on a plain right half,
  centered in it, without a card. The cancel dialog is redone after the Jump splash panel
  (`umaxica-apps-edge-jump`): square paper panel on a dark backdrop, brand line, centered actions
  with an ink-filled button. The left panel stays empty (owner, 2026-11-27). Both replace the
  earlier desktop and dialog decisions above.
- **Follow-up (owner, 2026-11-28).** Every sign-in, sign-up and session-limit step follows the same
  philosophy: the primary button spans the column, secondary text links sit centered under it,
  descriptions live in the fixed header slot, and choice lists use filled rows like the method rows.
- **Fixed-width right pane (owner, 2026-11-29).** On desktop the right pane is a fixed 40rem wide
  instead of half the screen, so the form looks the same at every desktop width; only the dark left
  panel grows.
- **Desktop footer at the page bottom (owner, 2026-11-29).** On desktop, as on the phone, the footer
  sits at the end of the page in normal flow: at the bottom of the viewport when the content is
  short, reached by scrolling when it is tall. It is not fixed and never overlays the content.
- **Implemented** in the shared Auth stylesheet and partials on 2026-11-27 (`DESIGN.md` updated).
- Island, wordmark bar and dialog share one set of CSS variables (`--island-top`, `--island-left`,
  `--island-w`), so they cannot drift apart.

Mockup: `tmp/mockups/access-ceremony-2026-11-27.html` (local, not committed). Measured with
Playwright at 390, 820 and 1440px: the island, tabs, title and method list start at the same
position on sign-in and sign-up, and the dialog opens at the island's position.

## Rules carried over

- No site chrome: no header, navigation, flash area, account menu, language or theme switcher
  (`adr/cosmos-base-surface-decomposition.md`, decisions 8 and 9). The logo is an image, not a link.
- Under the column: the `© YYYY UMAXICA` line and help, privacy and terms links only, each with
  `target="_blank"` and `rel="noopener noreferrer"`. No language selector; the locale comes from
  `Accept-Language` or the relying party's `ui_locales`.
- Sign-up / sign-in switching is two ordinary links directly under the wordmark bar (underline tabs,
  `aria-current="page"` on the current one). The bottom keeps only the cancel link, which confirms
  in a `popover`.
- One primary filled button; secondary actions are text links. Floating-label fields, 48px minimum
  controls, 16px minimum input text, visible focus ring, light and dark themes from
  `prefers-color-scheme`.
- Google and Apple buttons follow `docs/reference/third-party-sign-in-button-requirements.md`.
- Shared parts and one stylesheet (`docs/backlog/2026-11-20-access-shared-view-parts.md`).
- Appearance only: routes, controllers and flows do not change.

## Open questions

- Accent color for Umaxica; whether a graphic mark returns later in a form that does not affect
  layout.

## Next step

Build a static mockup of sign-in and sign-up at phone, tablet and desktop widths for owner review
before touching ERB; then update `DESIGN.md` with the approved desktop placement.
