# Session Resolution Times Follow the Viewer's Time Zone

Status: proposed. Owner: Access (Visa).

## Problem

The Visa App session-limit resolution page (`GET /sign/in/resolution`) lists each active session
with its creation time and last-use time. `Visa::App::Sign::In::ResolutionsController` formats both
with `l(..., format: :long)` under `config.time_zone = "UTC"`. The page accepts no time-zone input:
its query is limited to `transaction_ref`, `ri` and `lx`. A viewer outside UTC has to convert the
times in their head to tell their sessions apart, and the page does not say that the times are UTC.

## Options

- Server-side: resolve a time zone (for example from preference state) and render under
  `Time.use_zone`. This widens what the `:open` resolution page reads, so the input source, its
  validation and the fixed query-key set need a design decision.
- Browser-side: render `<time datetime="...">` in UTC and convert to the browser's local time in
  script. No new server input, but the page's CSP and the no-script fallback need review.
- Minimum: label the rendered times as UTC.

## Acceptance

- A viewer can read the session times in their own time zone, or the page states which zone it uses.
- Invalid or missing time-zone input has an explicit, tested outcome.
- The resolution page's trust boundary (query keys, browser binding, CSP) stays unchanged unless a
  recorded decision widens it.

## Related

- `docs/backlog/2026-11-20-app-session-limit-resolution.md`
- Session choices are listed oldest first since 2026-11-23.
