# English by default in Cockpit and Access staging

Proposed for Umaxica Apps Cosmos Cockpit and Umaxica Apps Cosmos Access.

## Rationale

Use staging to prepare for the applicable FAPI, OpenID Connect (OIDC), and OAuth 2.0 conformance and
certification work. A common English default lets reviewers follow browser flows across both
applications and lets maintainers capture reproducible screenshots and walkthroughs. The English
default is a project choice for review readiness. Protocol conformance and certification results
require separate evidence for the selected profiles.

## Proposed behavior

Both applications currently set the Rails I18n default to Japanese (`ja`) in their locale
initializers. Set the default to English (`en`) in staging for both applications and limit the
change to staging deployments.

Use English for human-facing pages when no supported language preference takes precedence. Continue
to honor explicit language selections through each application's existing preference handling,
including Japanese where supported. Preserve the current locale policies in other environments and
the existing OAuth and OIDC protocol contracts, including machine-readable error codes and redirect
behavior.

## Acceptance

- With a clean browser profile and no language selection, the staging entry pages in both
  applications render in English. Verify the default with a browser that prefers Japanese as well.
- Follow an applicable staging authorization flow from its entry page through sign-in and the return
  redirect. Verify that the English default is consistent across both applications wherever their
  pages are part of the flow.
- Where a Japanese language selection is supported, select it explicitly and verify that it takes
  precedence over the staging default.
- Confirm that the locale policy outside staging and the protocol responses used by conformance
  tests are unchanged.

See the [Access I18n architecture](../architecture/i18n.md) for translation bundle and key
requirements.
