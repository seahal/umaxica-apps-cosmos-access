# Design

This file owns UI/UX, visual appearance, layout, styling, and interaction design for every
user-facing view and screen.

## Rendering Stack

Every user-facing view and screen **MUST** be server-rendered ERB with Rails form helpers and
ordinary requests. Inertia, React and Vite-rendered screens **MUST NOT** be added
(`adr/cosmos-identity-without-inertia.md`). Turbo, Stimulus and other Hotwire libraries **MUST NOT**
be added or extended (`adr/access-without-hotwire.md`); remaining uses are removal-only. Where a
ceremony needs a browser API such as WebAuthn, use plain ES modules served by Propshaft as external
files, with no inline scripts or inline event handlers.

Why: ceremony data must not survive in browser history, and server-rendered requests keep
authentication decisions and session changes on their owning Rails surfaces.

## Visual Baseline

Every Access screen (Auth and Visa, App and Org) and every Cosmos RP ceremony page that copies it
**MUST** follow one minimal, responsive layout (owner, 2026-11-20;
`docs/backlog/2026-11-27-access-ceremony-design.md`). Each screen does one task: a service mark, one
title, at most one sentence of description, one field group and one primary action. Secondary
actions are muted text links (a `button_to` styled as a link when it must POST), never a second
filled button. A cancel link asks for confirmation in an HTML `popover` before it posts.

The phone layout is the design (owner, 2026-11-20, revised 2026-11-27). The ceremony column is
designed once at phone width and **MUST** keep the same order, grouping and spacing on every screen
size; tablet and desktop never regroup it into columns. The column (wordmark bar, card, footer)
**MUST** sit at a fixed top and left edge for each width and **MUST NOT** be centered vertically, so
moving between screens never moves the eye line; differences in content only extend the card
downward. The same markup serves every width; only CSS changes, with no device detection:

| Width                         | Arrangement                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| ----------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Phone, below 600px            | The column fills the screen with a 16px side gutter; the footer sits at the bottom and follows tall content.                                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| Tablet, 600px to below 1024px | The same column, 28rem wide, centered horizontally; the space around it is background.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     |
| Desktop, 1024px and above     | Split screen: the right pane has a fixed 40rem width on every desktop size (owner, 2026-11-29) and is a plain surface with the same column, 28rem wide, centered in it, without a card; it reads as a raised sheet, with its shadow falling on the panel along the seam. A full-height dark panel fills the rest of the width on the left and stays empty (owner, 2026-11-27). The footer sits at the end of the page in normal flow: at the bottom of the viewport on a short page, reached by scrolling on a tall one, never overlaying the content (owner, 2026-11-29). |

Why: one arrangement on every device keeps the experience identical wherever people sign in, and
lets the manual describe each screen once.

Spacing **MUST** come from one scale with distinct steps, so that distance shows what belongs
together (proximity): about 8px between a label, its field and its hint; about 24px between fields;
about 32px between groups (social buttons, the "or" divider, a form); about 48px between the title
block and the task. Equal gaps everywhere are not allowed, because they hide the grouping.

Inside the card, the primary button spans the column width, like the method rows, and a secondary
text link (for example "resend") sits centered under it (owner, 2026-11-28). Choice lists (radio or
checkbox) use filled rows like the method rows, without a fieldset frame. The cancel link is
centered under the card content. Its confirmation follows the Jump splash panel
(`umaxica-apps-edge-jump`): a square paper panel centered on a dark backdrop, a small spaced brand
line, a left-aligned heading and body, and centered actions with "keep going" as a text link and the
cancel action as an ink-filled square button. Text fields use a floating label built with CSS only.
Controls are at least 48px tall, input text is at least 16px, and the focus ring stays visible. The
footer holds only the copyright line on the left and the help, privacy and terms links on the right;
there is no language selector, site header or navigation (the locale comes from `Accept-Language` or
the relying party's `ui_locales`), and the logo is not a link
(`docs/backlog/2026-11-27-access-ceremony-design.md`).

Styles and repeated parts live in one shared stylesheet partial and shared ERB partials, reused by
every screen (`docs/backlog/2026-11-20-access-shared-view-parts.md`): the stylesheet
`app/views/auth/app/sign/_method_choice_style.html.erb`, and `_mark`, `_sign_toggle`,
`_social_method_buttons`, `_cancel` and `_footer` beside it. Every Auth HTML screen (App and Org)
renders `_mark` first in `body` (a text-only wordmark bar above the card; no graphic mark, which
broke the responsive layout), then a card with a `header` and an `.auth-app-body`. The header has
fixed slots: the first row holds the sign-in/sign-up tabs or the back control and keeps its height
when empty, then the title, then a description of at least two lines' height. New screens use the
same parts rather than adding styles of their own.

The auth-app CSS class prefix names the shared Auth presentation used by both App and Org; it does
not make those styles App-only.

Why: one task per screen and one set of parts let a single fix reach every screen. Auth adopts this
baseline first; Visa follows once Auth is done (owner, 2026-11-20).

Error and refusal responses that controllers return with `render plain:` **MUST** stay plain text;
do not turn them into HTML screens or apply this layout to them (owner, 2026-11-20). Why: a plain
text response carries no markup, script or links, so a refused or failed ceremony gives an attacker
nothing to render or follow.

## Color Theme

Every screen **MUST** provide light and dark themes. Use the validated Base Display Snapshot
and request-local theme override for presentation. When the resolved theme is system, follow
`prefers-color-scheme`. Colors are defined once as custom properties in the shared stylesheet
and redefined for dark mode there. Screens **MUST NOT** offer a theme switcher.

Why: a ceremony page has no settings to remember a choice in, and a switcher would be navigation
inside the ceremony.

## Contrast

Every text color, including secondary text, links, the footer and destructive actions, **MUST**
reach a WCAG contrast ratio of at least 4.5:1 against each surface it appears on, in both themes.
Check against both the page background and the card surface, and compute translucent colors after
compositing over that surface. Under `prefers-contrast: more` the shared stylesheet **MUST**
redefine the secondary text, link and separator tokens so that text reaches at least 7:1 and
separators are clearly visible. Recheck every ratio whenever a color token changes.

Why: ceremony screens are used by everyone who signs in, on phones in daylight and with reduced
vision; text a user cannot read is a step they cannot finish.

## Keyboard Interaction

User-facing views and screens **MUST** follow the applicable guidance in Apple's
[Human Interface Guidelines: Keyboards](https://developer.apple.com/design/human-interface-guidelines/keyboards).
Apply the guidance to the platforms and input methods supported by each surface, including browser
interfaces used with hardware or onscreen keyboards.

When implementing or changing keyboard interactions, implementers **MUST** consult the current
guideline and verify the affected interactions on the supported platforms. Reviewers **MUST** check
the applicable guidance during design and implementation review. Any platform-specific guidance that
does not apply to a browser interface **MUST** be identified with its reason in the change
description.

This requirement defines the design policy; it does not establish that existing interfaces have been
audited or conform to the guideline.

## User-Facing Copy Describes Outcomes, Not Internals

User-facing views, screens, messages, and error pages **MUST** describe what the user can do and
what happened, in terms of the user's task. They **MUST** keep internal implementation details out
of rendered text, including:

- architecture, components, services, or libraries in use
- internal state names, status values, flow steps, or identifiers
- validation order, verification mechanisms, rate limits, or other security controls
- data storage, retention mechanics, or processing pipelines

Why: exposed internals let an attacker infer security controls and their order, and let competitors
copy the design. Keep explanations of internal behavior in `docs/`, ADRs, and code comments.
