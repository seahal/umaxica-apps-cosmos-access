# Auth App sign screen appearance

Compared Access `308af3589` against the current App sign-in and sign-up choosers. The baseline
browser page was reconstructed from the historical `SurfaceLayout`, `Page`, method-choice components
and the original Auth App stylesheet compiled with Tailwind. It was rendered alongside the live
development pages in Chromium. This comparison covers the nonsocial portion of the page, independent
of the historical full application runtime.

| Viewport | Screen  | Heading top and font size | Method width × height | Radius |
| -------- | ------- | ------------------------- | --------------------- | ------ |
| 390 px   | Sign in | 92 px, 24 px              | 358 × 42 px           | 6 px   |
| 390 px   | Sign up | 92 px, 24 px              | 358 × 48 px           | 6 px   |
| 1280 px  | Sign in | 108 px, 30 px             | 448 × 42 px           | 6 px   |
| 1280 px  | Sign up | 108 px, 30 px             | 448 × 48 px           | 6 px   |

These measurements and the canvas color matched the historical reference. The native ERB forms keep
their existing actions and WebAuthn handling. The approved two-step passkey submission is retained.
The provider forms and their artwork were outside the visual comparison. Org was outside scope.
