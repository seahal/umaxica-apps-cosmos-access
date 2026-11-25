# Redact WebAuthn response data in diagnostics (WA-005)

Owner: Access observability. Status: Rails, Sentry and trace scrubbing implemented and tested
locally (2026-11-19). Deployed diagnostic sinks remain unverified.

At the [audit baseline](2026-11-18-webauthn-verifier-contracts.md), synthetic markers survived
Rails parameter filtering for bare response fields and the raw credential ID. Rails masked a
credential wrapper as a whole. The structured redactor used by Sentry preserved markers for
`signature`, `clientDataJSON`, `authenticatorData`, `attestationObject`, `userHandle` and `rawId`
even inside a credential structure. Disclosure would require such data to reach a diagnostic
sink. The audit tested local filters and found no evidence of production transmission.
[Rails filter](../../config/initializers/filter_parameter_logging.rb),
[redactor](../../lib/observability_redactor.rb) and [Sentry hook](../../config/initializers/sentry.rb).

## Decision and acceptance

Consider removing WebAuthn payloads from Rails parameters and structured monitoring events by
field and context. Verify both wrapped and unwrapped response shapes using synthetic markers.
Exercise the final sanitized request and exception event locally, including extra data and
breadcrumbs. Preserve useful request IDs and error classifications and ordinary unrelated IDs.
Begin with the existing [parameter-filter tests](../../test/unit/security/filter_parameter_logging_test.rb)
and [monitoring tests](../../test/unit/security/observability_redactor_test.rb). The proposal
concerns future diagnostic output. Any investigation or removal of retained logs is a separate
owner decision.
