# Registered client PAR verification

Base revision: `8098417d6`.

- Rails request tests covered Base and Core registrations in both realms, browser bootstrap,
  interactive Auth admission, silent `login_required`, and refusal of a PAR reference presented
  under a different client. The focused run passed 21 tests and 229 assertions.
- Chromium checked the Base App authorization and Toggle screens on development at 390, 768 and 1440
  pixels with JavaScript disabled. Both directions returned to the intended Auth page.
- Core interactive admission and silent authorization were tested through Rails. A complete Core
  account ceremony and token exchange were outside this browser check.
