# Scope the Auth and Visa browser version gate

Status: Pending review. Implementation starts after owner review.

The App and Org Auth and Visa bare controllers inherit a Rails modern-browser gate on
machine endpoints. Both Visa authority controllers also apply the gate across browser
actions and session APIs. In a local request probe, Safari 16 received 406 from health,
Discovery, JWKS, and UserInfo. With no User-Agent, health and metadata returned 200 and
UserInfo without an access token returned 401. The token and PAR endpoints do not
inherit these gates.

## Proposal for review

- Exempt machine-facing health, revision, UserInfo, Discovery, and JWKS endpoints from
  browser version checks. Preserve their existing authentication, content negotiation,
  and response contracts.
- Separate Visa browser actions from API actions when applying the gate in both App
  and Org. Review redirect-only actions and browser-originated session APIs individually
  before deciding whether they require a browser compatibility check.
- Keep the Rails modern-browser gate on ordinary `GET /sign/in` in both realms, as
  specified by the [sign-in continuation protocol](../../adr/sign-in-path-continuation-protocol.md).

## Regression coverage

- In both realms, send an older browser User-Agent and a request with no User-Agent
  to the affected machine endpoints. Verify their expected status and content type,
  including the standard authentication refusal on UserInfo without a token.
- In both realms, confirm an older browser receives 406 on ordinary sign-in GET and
  a supported browser can complete the existing sign-in and Visa browser flow.
- Confirm the Visa API authentication and protocol checks still apply, including
  the current token and PAR behavior.
