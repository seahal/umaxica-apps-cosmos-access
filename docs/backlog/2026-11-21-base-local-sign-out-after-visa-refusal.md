# Base logout recovery after Visa refuses the request

Status: Pending independent security review and owner approval. Implementation is deferred.

## Observed in Base App development

Base accepted the logout launch and redirected to Visa. Visa returned HTTP 403 with the internal
reason `missing_access_token` before confirmation. The original Base session remained usable. The
protected dashboard returned HTTP 200 and the sign-in entry returned HTTP 403 for the already
signed-in browser. The observed refusal does not establish why Visa's browser credential was absent.
Its short lifetime is one explanation worth testing.

## Candidate for review

Offer an explicit **Sign out of this service** action on Base, reachable even if the browser never
returns from Visa. The candidate uses a CSRF-protected, same-origin POST and revokes only the Base
session to which the action was issued. The user-facing result states the local scope and keeps
Visa's outcome unconfirmed. A missing or refused Visa response leaves the existing cancel and stop
rules in effect.

## Questions for the reviewer

- Can any cross-site request, stale form, or replay trigger local logout or affect a second account?
  Identify the session binding and the concurrency guarantees for the local revocation.
- Can a delayed response clear a newer session's Cookie after another tab signs in? Require that the
  newer session survive both request races and response reordering. Review server-side invalidation
  alone if safe Cookie deletion cannot be guaranteed.
- Does the UI distinguish a local logout, a confirmed Visa stop, a confirmed cancellation, and an
  unknown result? Verify that the existing 330-second bound after a verified Visa stop and the
  no-retry notification policy still hold.
- Does the action stay usable after a Visa refusal or outage, without an automatic OP redirect or
  dependence on a successful callback? Confirm the intended App and Org rollout scope separately.
  The observed incident was in App.

Related design is in [Visa logout screens](2026-11-20-visa-logout-screens.md). The relevant protocol
boundary is
[OIDC RP-Initiated Logout, Sections 2–4](https://openid.net/specs/openid-connect-rpinitiated-1_0.html#ValidationAndErrorHandling).
