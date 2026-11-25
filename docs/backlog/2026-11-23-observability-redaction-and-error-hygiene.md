# Observability Redaction, OTLP Export Restoration, and Client Error Hygiene

Status: Open (recorded from read-only code audit on 2026-11-23; expands and consolidates [`2026-11-22-security-audit-observability-redaction-and-otel-scrubbing.md`](2026-11-22-security-audit-observability-redaction-and-otel-scrubbing.md)).
Owner: Access observability.
Baseline: `72009faeee9c67eb0c73d704cbfe77223377d6f9` plus working tree.
Standards: OWASP ASVS 5.0 (V16.3, V16.4, V16.5); `adr/application-logging-boundary.md`; `docs/security/observability-boundary.md`; `generic/no-flash-messages.mdc`.

## Scope

Consolidates every sensitive-data leakage defect across Lograge access logs, `ObservabilityRedactor`, Sentry, OpenTelemetry (including broken OTLP export), and client-facing error handlers.

## Findings

### 1. [High] Lograge Logs Raw Query Strings on Relative Redirect `Location` Headers
- **Locations**: `config/initializers/lograge.rb:56-62`, `lib/observability_redactor.rb:110-117`
- **Mechanism**: For relative redirects (`location.start_with?("/")`), Lograge calls `ObservabilityRedactor.scrub_path(location)`, which only redacts `/ceremony_bindings/<ref>/confirmation` and **does not strip query strings**. Relative redirects carrying `?rt=`, `?entry_ref=`, `?result_ref=`, `?attempt_ref=`, `?code=`, or `?state=` write full raw query parameters to `$stdout` and `log/development.access.jsonl`.
- **Required fix**: Strip query strings and fragments inside `ObservabilityRedactor.scrub_path` (keeping path-segment redaction) and add regression tests for relative `Location` headers with sensitive query parameters.

### 2. [High] `ObservabilityRedactor` Hyphen Normalization Bug Leaks `X-Forwarded-For` / Sensitive Headers; Raw `request_path` Logged
- **Locations**:
  - `lib/observability_redactor.rb:29-32, 79-87`
  - `app/controllers/concerns/redirects_signed_target_support.rb:94` (dormant concern)
- **Mechanism**: `sensitive_key?` converts hyphens to underscores (`tr("-", "_").downcase`) and then checks `SENSITIVE_HEADER_KEYS.include?(normalized)` against hyphenated literals (`x-forwarded-for`, `x-request-id`, `set-cookie`, `x-csrf-token`, `dpop-proof`). None can match; `X-Forwarded-For` (client IP PII) and `X-Request-Id` also miss `SENSITIVE_KEY_PATTERN`, passing unredacted into Sentry `request.headers`/`request.env` and `JitLogEvent`. Separately, `redirects_signed_target_support.rb:94` logs unfiltered `fullpath` under `request_path` (which `scrub_string` does not scrub because it anchors URLs at `\Ahttps?://`).
- **Required fix**: Normalize `SENSITIVE_HEADER_KEYS` to underscored lowercase (matching `normalized`), ensure `request_path` values strip query strings, and remove or scrub `redirects_signed_target_support.rb`.

### 3. [High] Sentry & OpenTelemetry Scrubbing Gaps (`exception`, `message`, `contexts`, `span.events`) + Suppressed OTLP Exporter
- **Locations**:
  - `config/initializers/sentry.rb:8-26`
  - `lib/observability_span_scrubber.rb:16-32`
  - `config/initializers/opentelemetry.rb:90-107`
  - `config/initializers/lograge.rb` (`data[:exception]` unscrubbed, per 2026-11-22 finding)
- **Mechanism**:
  - Sentry `before_send` scrubs `request.*`, `extra`, `tags`, `user`, and `breadcrumbs`, but **never scrubs `event.exception` (`values[].value`), `event.message`, or `event.contexts`**.
  - `ObservabilitySpanScrubber.scrub(span)` scrubs only `span.attributes`, leaving `span.events` (`record_exception` messages/stacktraces), `span.status.description`, and `span.name` unscrubbed.
  - In `opentelemetry-sdk-1.13.1` (`configurator.rb:205`), calling `c.add_span_processor(...)` in `config/initializers/opentelemetry.rb:90` makes `@span_processors` non-empty and suppresses the SDK's default OTLP `BatchSpanProcessor`, so **no traces are exported at all** (and processor ordering vs exporter must ensure scrubbing runs *before* export).
- **Required fix**: Scrub `event.exception`, `event.message`, and `event.contexts` in Sentry, scrub `span.events`, `span.status.description`, and `span.name` in `ObservabilitySpanScrubber`, scrub `data[:exception]` in Lograge, and explicitly chain the scrubbing processor ahead of an OTLP `BatchSpanProcessor` so scrubbed traces actually export.

### 4. [Medium] `SignErrorResponses` Reflects Raw `exception.message` to Clients and Uses `flash[:alert]`
- **Location**: `app/controllers/concerns/sign_error_responses.rb:19-28` (included by `Visa::App::AuthorityController` and `Visa::Org::AuthorityController`)
- **Mechanism**: Rescued `ApplicationError` exceptions render raw `{ error: exception.message }` for JSON and set `flash[:alert] = exception.message` for HTML, leaking internal exception text to clients and violating `generic/no-flash-messages.mdc`.
- **Required fix**: Return fixed, allowlisted error codes/i18n messages (never raw `exception.message`) and eliminate `flash[:alert]` usage.

## Acceptance Criteria

- Relative `Location: /...?code=...&rt=...` headers log path-only without query strings in Lograge.
- `ObservabilityRedactor.sensitive_key?("X-Forwarded-For")` and all hyphenated headers return `true`.
- Synthetic secrets/tokens injected into exceptions, Sentry `message`/`contexts`, Lograge `exception`, and OTel `span.events` are redacted before export; OTLP exporter remains active after the scrubber processor.
- `SignErrorResponses` never reflects raw `exception.message` or writes `flash`.
