# Development secrets, diagnostic redaction and retained artifacts

Deferred for owner review at the [November 18 audit baseline](2026-11-18-security-review.md).
The observations below distinguish active consumers, historical disclosures and possible
diagnostic sinks.

## Tracked development values and historical exposure

The comparison covered 12 App/Org settings for identifier encryption keys and salts, OTP
verifier keys and identifier HMAC keys. All 12 effective values in the project's local direnv
environment equalled the corresponding tracked defaults. The comparison produced counts only.
Email and telephone OTP verifiers read their keys from the environment. Local public values
therefore provide no independent secrecy for those verifiers if someone also obtains the
persisted challenge data. Public OTP issuance was closed at the audit baseline.
The identifier blind-index helper instead reads its HMAC key directly from encrypted credentials.
Equality of the environment values alone does not establish which key protects every stored
identifier, production reuse, or access to any database.
[Development defaults](../../.envrc), [email verifier](../../app/models/concerns/email_ceremony_otp.rb#L212),
[telephone verifier](../../app/models/concerns/telephone_ceremony_otp.rb),
[identifier lookup](../../app/lib/identifier_blind_index.rb#L57) and
[realm encryption key provider](../../lib/realm_identifier_encryption_key_provider.rb).

The historical exposure investigation records disclosure through public Git history, specific
provider-side revocations or rotations, 247 unclassified historical scanner candidates, and
an earlier signing key that had not been compared with active material. It also records an older
tracked development environment file. Those counts describe the earlier exposures. The current comparison covered 12 settings. A separate low-confidence item is the
tracked pgAdmin password file with two literal entries. Its server definitions reference the
file. Current credential validity, actual pgAdmin consumption and reuse beyond development
were not checked.
[Historical investigation](../../evidence/2026-11-11-public-history-credential-exposure-K7Q2.md),
[pgAdmin server definitions](../../podman/pgadmin/servers.json),
[credential audit follow-ups](2026-11-10-credential-management-audit-followups.md) and
[secrets ownership backlog](2026-11-10-secrets-from-credentials-only.md).

**Decision on secret ownership.** Identify which consumers and environments still need each
tracked default, whether they ever process real records, and who owns the remaining historical
candidates. Existing evidence of provider-side removal can close the corresponding item.
Any future rotation of encryption keys needs a separate decision about retained data and
recovery. [Earlier rotation record](2026-11-08-github-actions-master-key-rotation.md).

## Errors, application logs, Sentry and CI

Rails parameter filtering covers common credential, authorization, cookie, email, telephone,
token and password fields. ActionMailer message logging is disabled. Access logging scrubs
paths and redirect locations. Sentry disables default PII collection and applies a structured
redactor before sending requests, extra data and breadcrumbs. These controls reduce the paths
through which raw requests and personal information can be retained.
[Rails filters](../../config/initializers/filter_parameter_logging.rb),
[mailer logging](../../config/application.rb), [access logs](../../config/initializers/lograge.rb)
and [Sentry hook](../../config/initializers/sentry.rb).

The WebAuthn review found that fields including `rawId`, `signature`, `clientDataJSON`,
`authenticatorData`, `attestationObject` and `userHandle` can survive structured filtering
when supplied to that sink. The impact depends on a real producer passing those values to a
diagnostic event. Public ceremonies were unavailable and the review established no production
transmission. The existing WebAuthn entry owns the field-level evidence and candidate regression
checks. [Structured redactor](../../lib/observability_redactor.rb) and
[WebAuthn diagnostic redaction](2026-11-18-webauthn-diagnostic-redaction.md).

The CI workflow uploads the Rails test log and screenshots after failure and retains the
artifact for seven days. A filter gap or sensitive rendered screen could consequently reach
artifact readers. The audit did not inspect retained artifacts, external logging systems or
error-monitoring accounts. The development exception-page exposure is tracked separately.
[CI artifact definition](../../.github/workflows/ci.yml#L421) and
[development diagnostics](2026-11-18-security-review-development-exposure.md).

**Decision on diagnostics.** If selected, verify the final application log, monitoring event
and CI artifact with synthetic data, including wrapped and unwrapped WebAuthn fields. Record
which fields remain useful for diagnosis and which are removed. Reviewing historical artifacts,
changing retention and rotating credentials are separate operational decisions.

## 2026-11-20 review follow-up

Static review of `79d4cc443aa8e1c771372bacd4fa5cc2ee91be9c` with local changes. Deployment reachability, runtime exploitation and remediation were unverified.

### Tracked development key defaults

Medium priority. Development cryptographic and OTP verifier defaults remain in the tracked environment configuration. The Access verifier was confirmed to consume its environment key. Impact depends on actual configuration and access to persisted data. Provision distinct keys for shared environments and account for existing encrypted data and pending challenges during rotation.
