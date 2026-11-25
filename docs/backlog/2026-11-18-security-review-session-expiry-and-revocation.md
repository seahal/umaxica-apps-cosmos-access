# Operator session expiry and revocation across Access and Governance

Status: Eight-hour Operator root lifetime implemented. Verification of revocation propagation
and the separate revocation transport work remain open. See the [audit baseline](2026-11-18-security-review.md) for the
reviewed revision and test scope.

## Default lifetime of an operator session

The eight-hour bound now uses the creation time of the original Operator browser session.
New roots persist the bounded deadline, and lookup applies the same deadline to retained
roots with longer stored values. Refresh rotation retains the earlier deadline. OP browser
cookies and renewed OIDC tokens are also capped at the effective root expiry. The 30-minute
Operator idle limit still applies. The client default lifetime remains 30 days.

### Audit baseline

The accepted maximum period for stale operator authority is eight hours. The
`OperatorToken` creation callback supplies an expiry when the caller omits one. The shared
`RefreshTokenable#default_lapses_at` adds the **client** refresh lifetime of 30 days.
`OperatorToken::LOGIN_SESSION_TTL` names the eight-hour operator lifetime, but the callback
does not use it. Rotation preserves the root's deadline. The resolver checks the stored deadline
and a separate 30-minute operator idle limit. Ongoing activity can satisfy the idle check while
the root is older than eight hours. This is a high-priority model-level discrepancy. New public
sign-in was unavailable at the baseline, and the review did not inspect existing rows for
overlong deadlines. [Operator model](../../app/models/operator_token.rb#L92),
[expiry and rotation](../../app/models/concerns/refresh_tokenable.rb#L361),
[lifetimes](../../app/values/security_token_lifetimes.rb),
[request-time resolution](../../app/resolvers/op_browser_session_resolver.rb),
[accepted bounds](../../adr/access-is-a-pure-openid-provider.md).

Decide how the absolute deadline should apply to creation, rotation and records created before
any correction. If selected, verify a still-active operator just before, at and after the
eight-hour boundary, including a rotation near expiry and an independent client-lifetime case.
The audit provides no estimate of affected retained sessions.

## What a local logout or revocation stops

Stopping a child RP grant ends refresh and new issuance for that grant. Other RP grants can
continue. Previously issued RP access JWTs can survive until their configured expiry, normally
five minutes from issuance with 30 seconds of clock allowance. Its deadline is set at issuance. Stopping the parent root also ends its
child grants. Access-side access-token authentication rereads the root from the writer without
query caching and refuses an inactive parent. The logout handler binds the grant, client, device
and subject. An external RP's local sessions and offline JWT checks have a separate enforcement
boundary. [Local stop scopes](../../app/operations/rp_session_revoker.rb),
[JWT lifetimes](../../app/values/security_token_lifetimes.rb),
[live root check](../../app/services/oidc_access_token_authenticator.rb),
[logout binding](../../app/controllers/concerns/sign_oidc_logout.rb).

Governance owns accounts, credential changes, disablement and roles. The audit did not establish
when account deletion, password change or loss of a role there propagates to Access or each RP.
It found no public general-purpose user API key issuance or verification route in Access.
For future acceptance, record the observed refusal point separately for each kind of credential,
each stop scope and each consuming application. [Ownership and accepted revocation delay](../../adr/access-is-a-pure-openid-provider.md),
[Access routes](../../config/routes.rb),
[related credential-version backlog](2026-10-26-credential-version-recheck-at-root-issuance.md).

## Historical finding: Governance push revocation (removed 2026-11-23)

The accepted architecture specifies a browser-carried pull, a same-subject requirement and
removal of the previous push receiver. The reviewed Visa App and Org routes still dispatched
signed push commands. The verifier checks the Governance signature, issuer, audience, realm and
bounded lifetime. The command checks the format of `actor` and `sub` separately. It does not
require equality. The operation locks records in the selected realm, checks device ownership and
commits the selected stops with a receipt. A caller would need a valid Governance signature and
the receiver's trust configuration for a command to have this effect. No anonymous administrative
write or real cross-application revocation was demonstrated. This medium-priority discrepancy
concerns the continued presence of the old authority path at the audit baseline.

The owner-directed [removal work order](../../plans/2026-11-14-governance-revocation-push-removal-work-order.md)
was implemented on 2026-11-23: the HTTP receiver, verification and command writer are gone, and no
replacement has been implemented. This closes the finding about continued exposure of the old
authority path. Both receipt tables remain because the APP authorization-result finalizer still
reads the APP receipt table; their historical records were not removed. Revocation propagation
through a browser-carried pull remains open. See the
[accepted architecture](../../adr/access-is-a-pure-openid-provider.md).
