# Retired App sign routes

Base revision: `ac8ba2459`.

Chromium reached the development Visa and Auth hosts at 390, 768 and 1440 pixels. Each width
returned 404 for Visa `/sign/in/limitation`, Auth `/sign/up/guard/telephone`, and Auth
`/sign/up/sentry`. These checks used a browser with no enrolled test credentials.

The focused Rails runs passed 2 tests and 15 assertions for limitation and default rate limiting, 2
tests and 22 assertions for the telephone guard and existing registration entry, and 2 tests and 19
assertions for the signup sentry and existing Toggle admission. The changed Ruby files passed scoped
RuboCop at each commit. The browser checks cover retired URL behavior.
