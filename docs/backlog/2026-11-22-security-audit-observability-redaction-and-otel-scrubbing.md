# Observability redaction gaps and OpenTelemetry span scrubbing ordering/normalization bugs

Status: open (Medium findings from 2026-11-22 security audit).
Baseline: `eda79a9a2e3899f47aab3b547fb4e4d00a38e496` plus working tree.
Related: [`2026-11-18-security-review-diagnostics-and-secrets.md`](2026-11-18-security-review-diagnostics-and-secrets.md),
[`docs/security/observability-boundary.md`](../security/observability-boundary.md).

## Affected locations

- `config/initializers/opentelemetry.rb:11-12`, `68-108`
- `lib/observability_span_scrubber.rb:8-14`, `16-53`
- `config/initializers/sentry.rb:8-26`
- `lib/observability_redactor.rb:15-32`, `79-86`
- `config/initializers/lograge.rb:54-64`

## Observations

1. **OpenTelemetry processor ordering and coverage**:
   - `config/initializers/opentelemetry.rb:90-107` registers the `on_finish` scrubbing processor via
     `c.add_span_processor(...)` after SDK defaults without guaranteeing it runs before the export
     processor (also noted by the inline FIXME on lines 11-12).
   - `lib/observability_span_scrubber.rb:8-14` omits modern OpenTelemetry Semantic Conventions
     attributes (`url.full`, `url.query`, `url.path`, `db.statement`, `db.query.text`) and does not
     scrub `span.events` (including `exception.message` from `span.record_exception`).
   - `SENSITIVE_ATTRIBUTE_KEYS` includes hyphenated names (`"http.response.header.set-cookie"`,
     `"set-cookie"`), while `sensitive_attribute_key?` (line 46) normalizes `-` to `_`, making
     those entries unreachable.
2. **`ObservabilityRedactor` hyphen normalization bug and missing patterns**:
   - `lib/observability_redactor.rb:29-32` lists hyphenated header names (`"x-forwarded-for"`,
     `"x-request-id"`, `"set-cookie"`, `"x-csrf-token"`, `"dpop-proof"`), while `sensitive_key?`
     (line 80) normalizes `-` to `_`. Consequently, `"x-forwarded-for"`, `"x-request-id"`, and
     `"HTTP_X_FORWARDED_FOR"` never match `SENSITIVE_HEADER_KEYS` or `SENSITIVE_KEY_PATTERN`.
   - `SENSITIVE_KEY_PATTERN` (lines 15-28) omits several sensitive parameters present in
     `config/initializers/filter_parameter_logging.rb:6-70`, including `telephone`, `birthdate`,
     `ssn`, `cvv`, `cvc`, `jwk`, `jwks`, `pem`, `keyset`, `salt`, `turnstile_response`, `sid`,
     `entry_ref`, `binding_ref`, `confirmation_ref`, `transaction_ref`, and `logout_intent_proof`.
3. **Sentry and Lograge exception scrubbing gaps**:
   - `config/initializers/sentry.rb:8-26` scrubs `event.request.*`, `extra`, `tags`, `user`, and
     `breadcrumbs`, but does not scrub `event.exception&.values`, `event.message`, or
     `event.contexts`.
   - `config/initializers/lograge.rb:54-64` scrubs `data[:path]` and `data[:location]`, but does
     not scrub `data[:exception]`.

## Recommended remediation

- Order the OpenTelemetry span scrubber explicitly ahead of a single configured export processor (or
  wrap the exporter), normalize `SENSITIVE_ATTRIBUTE_KEYS` to underscores, add `url.full`,
  `url.query`, `db.statement`, and `db.query.text`, and scrub `span.events`.
- Normalize `ObservabilityRedactor::SENSITIVE_HEADER_KEYS` to underscore form (including
  `http_x_forwarded_for` / `x_forwarded_for`) and align `SENSITIVE_KEY_PATTERN` with
  `filter_parameter_logging.rb`.
- Scrub `event.exception&.values`, `event.message`, and `event.contexts` in Sentry's `before_send`,
  and scrub `data[:exception]` in Lograge's `before_format`.
