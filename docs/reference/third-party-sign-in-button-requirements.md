# Third-Party Sign-In Button Requirements

Design constraints that must not be changed on Google and Apple sign-in buttons.

## Scope

Applies to every Google and Apple sign-in entry point on the `app` surface: the sign-in page, the
sign-up page, the social ceremony start page, and the link action on the settings pages.

The `org` surface uses Microsoft Entra ID; Microsoft brand rules are outside this document. The
`com` surface has no social sign-in.

## Why these are MUST NOT items

Google and Apple both make correct button presentation a condition of using their identity service.
Non-compliance is not a style disagreement: it can cost API access, block App Review, and create
trademark and contract liability. Treat every item below as a hard boundary. If a design requirement
conflicts with one of these, the design requirement loses.

Do not invent a button. Do not approximate one from memory. Read this page and the linked official
sources before writing button markup.

## Google — MUST NOT

- Alter the size or colour of the Google "G" logo. Only the standard colour version is permitted.
- Use a monochrome "G", a self-drawn icon, or a superseded Google logo.
- Show the "G" icon alone, without a button boundary and accompanying text.
- Place the standard "G" on any background other than the approved themes: light `#FFFFFF`, dark
  `#131314`, or neutral `#F2F2F2`.
- Use "Google" alone as the label, without an action verb.
- Use any call to action other than "Sign in with Google", "Sign up with Google", or "Continue with
  Google".
- Distort the aspect ratio when scaling.
- Present the Google button less prominently than other third-party sign-in options.

### Google — required and permitted values

- Text colour: `#1F1F1F` on the light and neutral themes, `#E3E3E3` on the dark theme.
- Font: Google Sans Medium, weight 500. The shared 48px button uses a 20px/24px label to match
  Apple's button text size and keep both providers equally prominent.
- Web and Android padding: 12px before the logo, 10px after the logo, 12px after the text. iOS
  padding: 16px, 12px, 16px.
- Shape: rectangular or pill.
- Localising the label into the interface language is encouraged.

## Apple — MUST NOT

- Use any title other than "Sign in with Apple", "Sign up with Apple", or "Continue with Apple".
- Change the general button shape: rectangular for logo plus text; circular or rectangular for
  logo-only.
- Recolour the logo or the title. They are black together or white together, never a custom colour.
- Use any appearance other than black, white, or white with outline.
- Recreate, redraw, or trace the Apple logo. Only official artwork from Apple Design Resources may
  be used.
- Go below the minimum size of 140pt wide by 30pt high.
- Crowd the button. The minimum margin is 1/10 of the button height, the minimum right margin is 8%
  of the button width, and a logo-only button stays at a 1:1 aspect ratio with no added horizontal
  padding, because the supplied artwork already includes its padding.
- Make the button smaller than other sign-in buttons, or place it where a user has to scroll to
  reach it.

### Apple — permitted variation

- Corner radius anywhere from square corners to a capsule.
- Title font weight and size, and all-caps casing where the surrounding interface requires it.
- Background texture or subtle gradient, within black or white.
- Button bezel and drop shadow.
- Logo inset, to align the logo with other providers' logos.

A custom button must remain instantly identifiable as a Sign in with Apple button. For a logo plus
text button, use the system font with the title at roughly 43% of the button height, and match the
logo height to the button height.

Apple's own web button component accepts these values, which also bound what a custom button should
look like:

| Attribute            | Allowed values                                      |
| -------------------- | --------------------------------------------------- |
| `data-type`          | `sign-in` (default), `continue`, `sign-up`          |
| `data-color`         | `black` (default), `white`                          |
| `data-border`        | `true` (default), `false`                           |
| `data-border-radius` | 0–50 (default 15)                                   |
| `data-width`         | 130–375, or `100%` (default)                        |
| `data-height`        | 30–64, or `100%` (default)                          |
| `data-mode`          | `center-align` (default), `left-align`, `logo-only` |

## Artwork

Use official artwork only. Commit the files to this repository; do not hot-link a provider CDN, and
do not redraw a logo by hand.

### Google — in the repository

`public/images/social/google_g_light.svg` and `google_g_dark.svg` are the official icon-only "G"
artwork (`Android + Web/SVG/{Light,Dark}/Theme=…, Show text=No, Shape=Pill`), taken unmodified from
Google's `signin-assets.zip` (downloaded 2026-11-20 from
<https://developers.google.com/static/identity/images/signin-assets.zip>); only the file names were
changed. The button is HTML, not a picture of a button, so its label can be localised as the
guidelines encourage: light theme fill `#FFFFFF`, 1px stroke `#747775`, text `#1F1F1F`; dark theme
fill `#131314`, stroke `#8E918F`, text `#E3E3E3`; 48px tall, rectangular with a 10px corner radius
(the shared `--auth-radius`, owner 2026-11-27); padding 12px, a 20px "G", 10px between the logo and
label, and 12px after the label. The 40x40 SVG is presented through a centred 20x20 window to reveal
its unmodified 20x20 "G" artwork. The label uses Google Sans Medium at 20px/24px with Roboto and
Arial as fallbacks (the font is not fetched from Google, so no request leaves the ceremony page).
The dark artwork and colours are selected with `prefers-color-scheme`.

### Apple — in the repository

`public/images/social/apple_logo_white.svg` (black button) and `apple_logo_black.svg` (white button)
are the unmodified "Left-aligned - White/Black - Medium" SVGs from Apple Design Resources'
`Logo-Sign-in-with-Apple.dmg` (downloaded 2026-11-20 from
<https://devimages-cdn.apple.com/design/resources/download/Logo-Sign-in-with-Apple.dmg>); only the
file names were changed. The button is black with white logo and title on light backgrounds and
white with black logo and title on dark backgrounds (no outline on dark, per the HIG), 48px tall,
the same 10px corner radius, and the same full width and 20px/24px, weight-500 title as Google's
button. The SVG's intrinsic 31:44 aspect ratio is preserved while it is scaled to 48px tall; it is
not cropped. The artwork includes horizontal padding, so the CSS gap is 1.5px and the visible
logo-to-title gap is about 10px. The title uses the system font and the button keeps 8% horizontal
padding. The title comes from the locale; every value is on the permitted call-to-action list.

Both buttons are the same size, full width of the column and stacked in `.auth-app-social`, because
each provider requires that its button is not less prominent than the other's.

Community Sketch and Figma files that reproduce the buttons are not official artwork and must not be
used as the source. <https://appleid.apple.com/signinwithapple/button> is useful for previewing
colour, corner radius and size, but it is not an artwork download.

## Sources

- Google: <https://developers.google.com/identity/branding-guidelines>
- Apple, Human Interface Guidelines:
  <https://developer.apple.com/design/human-interface-guidelines/sign-in-with-apple/>
- Apple, web button reference:
  <https://developer.apple.com/documentation/signinwithapple/displaying-sign-in-with-apple-buttons-on-the-web>
- Apple Design Resources: <https://developer.apple.com/design/resources/>

Apple's Human Interface Guidelines pages render client-side. Their content was read through Apple's
documentation JSON endpoint for the same paths.
