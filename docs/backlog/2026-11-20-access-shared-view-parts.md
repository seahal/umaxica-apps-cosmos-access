# Access: Consolidate Screen Styles and Parts Into Shared Files (2026-11-20)

Owner: Access (`auth`, `visa`). Status: decided (owner, 2026-11-20), not started. Appearance follows
`DESIGN.md`.

## Problem

Access screens are built separately and drift apart. State at 2026-11-20:

- Three style sources: `app/views/shared/ui/_standalone_ceremony_style.html.erb`,
  `app/views/auth/app/sign/_method_choice_style.html.erb`, and inline styles in
  `app/views/layouts/visa/{app,org}/inertia.html.erb`.
- About 15 Auth App screens write their own heading, form, method list and cancel action.
- Shared parts existed before and were deleted during the Cosmos split (for example `auth/shared/*`
  and `base/shared/step_up_*` in fbc9d138a, `oidc_authorization_handoff` and
  `authorization_continuation` in 727cdb560). Each screen was then rebuilt on its own, so one fix no
  longer reaches every screen.

## Decision (owner, 2026-11-20)

Clean this up step by step. Whatever can be made the same goes into one file and is reused. No
enforcement test that fails a build on a stray `<style>` for now; that would be too strict at this
stage.

## Intended shape

- One stylesheet partial for every Access screen (Auth and Visa, App and Org), replacing the three
  sources above.
- Shared ERB partials for the repeated parts: page frame and card, page header, heading and
  description, text field with error, primary button, muted text link, method list, error block,
  step indicator, one-time code field, cancel action (see the confirmation dialog item below).
- Responsive from one file: phone (< 600px, full width with 16px gutter), tablet (600-1024px, 28rem
  card, top aligned), desktop (>= 1024px, centered both ways, per the centered ceremony layout
  item). 48px controls, 16px minimum input font, no hover-only interaction.
- Convert screens as they are touched; no big-bang rewrite. The Visa logout screens move onto the
  shared parts as part of NI-001 in
  [`2026-11-19-remove-inertia-rails.md`](2026-11-19-remove-inertia-rails.md).

## Related

- Cancel confirmation (owner, 2026-11-20): every cancel action asks for confirmation before ending
  the ceremony, using the HTML `popover` attribute (`<button popovertarget>`), not Stimulus. The
  popover holds the existing cancellation POST (`button_to`) and a "continue" action that closes it.
  No JavaScript is added; a browser without popover support falls back to today's direct POST. This
  is one shared cancel partial used by every screen that offers cancel.
- [`2026-11-10-access-centered-ceremony-layout.md`](2026-11-10-access-centered-ceremony-layout.md)
