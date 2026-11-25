# App sign toggle returns 410 on stale page binding after intent switch

Status: Pending. Recorded on 2026-11-25 from development log diagnosis. No code changes made.

## Observed

In `log/development.access.jsonl` (lines 12223–12235) and `log/development.log`:

- `POST /sign/toggle` succeeded (`303` through `/oidc/toggle` -> `/ceremony_bindings` ->
  `/ceremony_bindings/:ref/confirmation` -> `/ceremony_bindings` -> `200 GET /sign/in`), switching
  the active admission intent from `sign_up` to `sign_in`.
- Immediately afterward, another `POST /sign/toggle` returned `410 Gone` with log event
  `auth.sign_entry_exit.refused` (`reason: "page_binding_mismatch"`).
- Subsequent requests to `GET /sign/up` returned `400 Bad Request` (active admission intent is now
  `sign_in`), and `GET /sign/up/telephone/new` and `GET /sign/up/email/new` returned
  `422 Unprocessable Content`.

## Likely cause

Browser back-navigation or a second tab holding an older `/sign/up` page whose `ceremony`
parameter no longer matches the updated `session[BaseFapiAuthAdmission::SESSION_KEY]`, followed by
clicking links or reloading `/sign/up*` while the session's active admission intent is `sign_in`.

## Next steps

- Confirm expected UX when a user navigates back to a stale `/sign/up` or `/sign/in` page after
  toggling intent, and whether a clearer recovery path is needed.

## Context

- Local checkout at diagnosis: `a78de49b62ce2327765fdacb59208c3efc4cbee7` with uncommitted
  working-tree changes.
