# Session management

Applies to session establishment, pending sign-in and revocation on every supported surface.

- SESSION-1: A successful session-establishment result means committed session authority; pending
  sign-in and recorded authentication evidence do not masquerade as an issued session.
- SESSION-2: Cookies, current-resource state and success audit follow the committed establishment; a
  refusal or failed transaction does not produce success state.
- SESSION-3: Root-login cooldown uses the root-login establishment anchor, not refresh, step-up or
  RP connection times; refusal does not disclose account existence or the remaining interval.
- SESSION-4: Issuance and revocation failures remain failures; database errors are not treated as
  absent sessions or successful revocations.
- SESSION-5: On authentication-token DBSC endpoints, malformed Structured Field identifiers and
  identifiers that do not match the current record cannot issue or replace a challenge or set a
  cookie. A syntactically valid stale identifier receives an explicit session termination.
  HTTP strings are decoded once and response values are serialized with escaping.
- SESSION-6: DBSC operational logs retain no identifier, proof or challenge values, including
  prefixes. Malformed or out-of-range proof timestamps produce explicit refusals.

- SESSION-7: Across all surfaces, application-signed and encrypted messages accept JSON only.
  Authenticated Marshal payloads are refused without a legacy-reader fallback
  ([message serializer configuration](../../config/application.rb)).

- SESSION-8: Visa App and Org offer DBSC to unbound roots at sign-in completion. A declined or
  failed registration leaves the session unbound. DBSC availability has no application setting.
- SESSION-9: Visa DBSC registration and renewal verify distinct, expiring, single-use challenges.
  A registration proof can identify the current root without root cookies. The server stores
  only the registration challenge digest and refuses conflicting root cookies. Cross-site
  requests and attempts to replace an existing key leave the binding unchanged.
- SESSION-10: The Visa root owns its binding. Ordinary refresh of a bound root requires the current
  unexpired bound cookie, refuses and revokes on failure, and preserves the binding across
  successful root replacement. Device Session owns the stable identity and root pointer.
  [Visa DBSC decision](../../adr/dbsc-scope-authentication-refresh-tokens.md)
- SESSION-11: Committed Visa root issuance and Auth sign-in handoff clear their owning pre-auth
  Rails session state; App session-limit resolution retains its browser nonce until issuance
  commits. Auth step-up completion/cancellation deletes `auth_sid` and resets the Auth session; Visa
  step-up completion deletes only the admission nonce and keeps the OP root cookies. Visa refresh
  refusal clears OP cookies and resets the Visa session, while an unauthenticated/no-session OIDC
  logout GET leaves both cookies and session state untouched.
- SESSION-12: Visa APP and ORG browser-session resolution reads the matching principal-wide
  authority-stop cutoff on the writer and refuses a root when its `authentication_epoch` is below
  the cutoff; equality remains valid.
- SESSION-13: Visa APP and ORG OIDC result finalization refuses authentication older than a matching
  all-sessions Governance receipt or principal-wide authority-stop cutoff before issuing a root or
  admitting an APP session-resolution flow.
- SESSION-14: An authenticated replay of a rotated Visa browser root stops its device session, all
  roots and grants attached to that device, and leaves sibling devices active. Replay is checked
  before current-root idle, DBSC, legacy, or DPoP prerequisites; failures on the current root retain
  their existing refusal behavior.

- SESSION-15: Across all Access surfaces, the host-local Rails session cookie expires 31 minutes
  after issuance or renewal. [Session reset policy](../security/session-reset-policy.md)

Sources: [root-login boundary](../../adr/root-login-establishment-boundary.md),
[session issuance rule](../../.agents/harnesses/rules/project/session-issuance.mdc),
[logout and session management](../security/logout-session-management.md),
[refresh token rotation](../security/refresh-token-rotation.md),
[session and token authority](../security/session-token-authority.md). The
[DBSC header boundary](../architecture/dbsc.md#http-header-boundary) owns the wire contract.
Implementation paths and test inventory remain in those sources; this list records no test result.
