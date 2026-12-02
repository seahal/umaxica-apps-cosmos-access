# Authentication

Applies to local Auth APP/ORG credential ceremonies and Visa APP/ORG OpenID Provider behavior.
Requirements for relying-party clients describe external integrations whose callbacks, sessions, and
browser routes belong to their own repositories. These are durable requirements, not current
verification results.

- AUTH-1: State-changing browser requests retain Rails CSRF, Origin and Fetch Metadata protection;
  ceremony binding adds protection rather than replacing it. Scoped exceptions: the Sign-in path
  continuation GETs of `adr/sign-in-path-continuation-protocol.md` (the six D-100/D-101 conditions)
  and the Back-Channel Logout receiver (`ActionController::API`, Logout Token signature only).
- AUTH-2: A browser-bound ceremony refuses stale, mismatched, cross-browser and replayed admission.
  An attached reference advances only when the current host-only `auth_sid` identifies its exact
  active Auth continuity row; mismatch on the Auth entry or direct `/ceremony` endpoint returns 409
  before state change and issues no session/Auth cookie or DBSC header. APP social login callbacks
  also match the ceremony row captured at provider start to the active row resolved from the current
  `auth_sid` before consuming OAuth state; mismatch returns the shared 409 without consuming state,
  changing either ceremony, or issuing Auth cookies/DBSC. State-consuming Design D continuation GETs
  require Fetch Metadata navigation/document, verify the host-only browser binding before touching
  the one-time record, consume atomically, return the same next redirect for a same-browser repeat
  only within 10 seconds of the original issuance, send `no-store` and `no-referrer`, and leave a
  clean final URL. The deadline is absolute for both redemption and every same-browser repeat;
  `redeemed_at` does not open or extend a repeat window. Visa result, cancellation, switch and
  silent-SSO display GETs are read-only; their existing same-origin authorization POST revalidates
  and commits the signed continuation. HEAD and all other non-navigation requests are refused.
- AUTH-3: Missing or contradictory authentication evidence produces an explicit refusal, without
  inferring another actor, credential, browser or assurance level.
- AUTH-4: Auth supplies ceremony continuity, not an independent general login session or authority
  token issuer; preserve the explicitly accepted admission-binding exception.
- AUTH-5: App Apple/Google link completion requires a live Ticket grant. A callback or grant begun
  before Source unlink or account termination cannot authenticate a later owner, reattach or sign up
  the released subject; the release proof survives removal of the app identity row. Org Microsoft
  Entra ID is company-owned and is not automatically unlinked by app account withdrawal.
- AUTH-6: The Device sign-in mock is retired: `/sign/in/device` reaches no controller and sign-in
  selection offers no device option, while the remaining sign-in methods keep working.
- AUTH-7: Auth and Visa require a valid CSRF token on state-changing requests, including JSON and
  same-origin requests with Fetch Metadata. A missing or invalid token or an origin mismatch is
  refused before any update or flow issuance. Protocol callbacks keep their own state, nonce, PKCE
  and signature checks, and passing through Jump exempts nothing.
- AUTH-8: Initial issue, OIDC Code exchange, Refresh and credential reissue preserve the bound
  root's authentication context. Org Emergency Access follows ordinary policy rules and never gains
  Step-Up through a continuation. OIDC Access authentication requires an explicit known string
  `authn_ctx` matching the current bound root; absent, malformed and mismatched claims refuse.
  Canonical SQL NULL on an org root means Normal; it is not an absent Access claim. App remains
  Normal-only. Preserve the independent Refresh authority, replay protection, root lifetime and
  root-login cooldown when correcting rejected credentials. See
  [Org authentication context](../security/org-emergency-access.md#authentication-context-and-token-claims).
- AUTH-9: Only an ACTIVE, unexpired, unrotated root token with a usable device session can
  authenticate Browser RP requests, issue or refresh OIDC credentials, establish Step-Up, or
  continue credential ceremonies. Historical `RESTRICTED` (103), expired, revoked and unknown
  statuses fail before principal creation. Waiting and non-Full Access sessions cannot reach MFA
  reset; the retired RestrictedSessionGuard is not an alternate authentication boundary.

- AUTH-10: In separated RP cell processes, Refresh resolves only the opaque local session public ID.
  An ended session, revoked OP binding or disabled local principal prevents dispatch. Before
  installing a response, recheck its exact issuer/client/realm/subject/sid and local generation
  under the binding-before-session lock order shared with callback and logout. A mismatched or
  unverifiable response never advances the installed generation or changes credential metadata.
- AUTH-11: Refresh rotates on every use with no grace period and no stored replay (D-25). Reuse of
  the consumed predecessor answers `invalid_grant` and revokes only that grant's family, never the
  OP Root Session; an unknown or malformed credential revokes nothing. The RP never resends a
  credential after an indeterminate commit; it clears the cookies instead.
- AUTH-12: A refused refresh on a top-level HTML navigation starts exactly one new Authorization
  Code flow with `prompt=none` (new state, PKCE, nonce); `login_required` leads to the interactive
  `GET /sign` entry without another silent attempt (D-80, D-110). Browserless refresh failures
  answer 401. RP token exchanges have a two-second total HTTP budget within a four-second dispatch
  budget; network deadlines never interrupt a database transaction.
- AUTH-13: Callback and back-channel logout select the fixed cell writer and serialize on the same
  sid anchor. Callback checks fresh writer time after acquiring it, refuses expired authority and
  disabled principals, and cannot reopen a logout tombstone. Concurrent duplicate logout deliveries
  return the committed result with one receipt, rather than failing its unique index.
- AUTH-14: An external RP reissue flow locks and reloads its canonical actor before OP
  device/root/grant claim updates, refuses stopped or superseded-epoch authority, and leaves claims
  unchanged on refusal. Token rotation separately rechecks current actor authority through the Visa
  OP commit. This is an external client contract, not an Access RP route.
- AUTH-15: Separated RP request authentication reads local session, binding and principal without
  query-cache reuse from the fixed cell writer, and compares local expiry with its fresh database
  clock. Application clock lag and a caller's reading role cannot extend that local authority.
- AUTH-16: OP Refresh refuses a Grant whose contract epoch is missing or differs from the realm's
  current epoch with `invalid_grant`, without rotating or rewriting it; a pre-cutover family is
  never restamped into the current profile.
- AUTH-17: An RP verifying OP-issued JWTs uses only the fixed public JWKS. An unknown key ID gets at
  most one refetch; while that fetch fails, the unknown key stays untrusted and an already cached
  key remains usable only within its fresh and bounded stale windows. Concurrent requests sharing a
  cold JWKS client reuse the fresh key fetched by the first request when the distributed window
  identifies that key as recently published (D-144).

- AUTH-18: APP/ORG Passkey lifecycle mutations and their audit outbox facts share the owning
  principal transaction. Additional metadata cannot replace the authoritative surface, target UUID
  or actor reference. Delivery preserves nil system actors and business occurrence time after
  credential deletion; retry after Chronicle commit before acknowledgement creates no second event.
  See [Passkey lifecycle and audit](../security/passkey-lifecycle-and-audit.md).
- AUTH-19: APP/ORG sign-in and APP sign-up: a Visa → Auth admission reference (`entry_ref`) or an
  Auth → Visa result reference presented from any browser other than the one that started the flow
  never attaches a ceremony that Visa confirms, never redeems the admission, never yields an
  authentication result Visa accepts and never establishes an OP Root Session. Its worst effect is
  denying the legitimate attempt while the reference lives (an accepted residual risk; the user
  restarts). Re-verify with foreign-browser refusal tests at attach, confirmation, redemption and
  result receipt whenever the sign-in or sign-up relay components change. Two same-browser first
  admissions made without an existing `auth_sid` may leave more than one admitted ceremony; the last
  delivered `auth_sid` selects the only reachable target. A request for another admitted target
  returns 409 without changing either attempt or issuing authentication cookies or DBSC headers. See
  [Auth/Visa authority](../architecture/base-auth-seven-rp-boundary.md).

- AUTH-20: APP email and telephone sign-up entry requires explicit policy consent (`"1"` or JSON
  `true`); telephone entry also requires explicit MFA-use consent. Missing, null, empty, unchecked
  and unsupported consent values refuse before creating registration or OTP artifacts.
- AUTH-21: APP sign-up entry is fail-closed (D-177). A second entry submit while the browser's
  attempt is not terminal with completed cleanup is refused (422) and preserves the flow, locator,
  pending contact, principal and proof, queuing no OTP; no controller ends or cleans the earlier
  attempt. A birthdate of today or later is never written; it receives a 422 and leaves the
  checkpoint active. A birthdate before today satisfies the sign-up age rule (D-178, R-AU-50).
  Stuck-registration reporting is read-only and logs identifiers, not contact values; report failure
  does not interrupt cleanup. An operator retries only a diagnosed, capped terminal Flow through the
  existing cleanup service; a missing-Flow case remains held for escalation (D-180). See
  [contact entry](../security/sign-up-sequence.md#contact-entry-validation-and-replacement) the
  [stuck registration runbook](../runbooks/stuck-sign-up-registration.md), and
  [sign-up eligibility](../policy/signup-eligibility.md).

- AUTH-22: Protected CAPTCHA entry points reject missing and failed tokens server-side. Enabling
  outage degradation still refuses missing/empty tokens, failed challenges and missing secrets; only
  explicitly upstream-unavailable results may pass under the incident flag. See
  [Turnstile](../security/turnstile.md).
- AUTH-23: APP email sign-in resend requires confirmed admission, original browser/surface binding
  and an unexpired authenticated state. Cross-browser, expired and retargeted states cannot
  dispatch; destination cooldown and verification budgets remain effective. This bound continuation
  needs no fresh CAPTCHA. See
  [resend exception](../security/turnstile.md#email-sign-in-resend-exception).
- AUTH-24: APP unbound email candidates cannot select an actor or receive login/recovery OTP, even
  if their email status says VERIFIED. Rejected attempts preserve the candidate and issue no login
  credentials. See [binding contract](../security/identity-resolution-and-credential-binding.md).
- AUTH-25: APP security-lock recovery requires the existing verified effective email OTP proof and
  an eligible account lock. Recovery authority is scoped to lock recovery and does not itself issue
  a login session or reset a password. See
  [recovery scope](../security/credential-gateway.md#current-security-lock-recovery-scope).

- AUTH-26: First-party Auth/Preference access and OIDC token verification applies the fixed
  30-second clock-skew allowance to `iat` as well as applicable `nbf`/`exp` checks. Expired-access
  decoding for logout/revocation relaxes only expiration and never authorizes a request. Apple
  RS256/RS512 verification behavior remains covered by the accepted upstream drift contracts. See
  [JWT validation decisions](../../adr/jwt-validation-and-key-risk-decisions.md).

- AUTH-27: Known and unknown Secret identifiers use the same normalized identifier attempt
  partition. Distributing requests across IPs never reveals lookup success through the account
  attempt limit. Independent IP limits remain enforced.
- AUTH-28: Org Emergency options disclose no real credential descriptors, including across repeated
  requests. Challenge cookies use fixed-length selected-Operator binding or a non-authenticating
  sentinel. Missing, disabled, wrong-owner and invalid-signature Passkey assertions share the
  generic credential refusal and verification response floor.
- AUTH-29: APP withdrawal and security-lock recovery keep real/dummy session payload lengths equal,
  cover complete OTP issuance with the response floor, and never authenticate dummy state.
- AUTH-30: Closed Org invitation provisioning refuses every invitation state before code lookup,
  preserves existing records and retains the common surface rate limit. See
  [nondisclosure decisions](../../adr/credential-response-nondisclosure.md).

- AUTH-31: APP/ORG authorization-code coordination preserves the request validator's protocol error
  classification: an unsupported response type is `unsupported_response_type`, an inactive resource
  is `access_denied`, and a disallowed scope is `invalid_scope`. Refused requests return no success
  redirect; missing required parameters remain `invalid_request`. See
  [authorization request profile](../../adr/oidc-authorization-request-profile.md).

  Repeated recognized authorization parameters are refused from the raw query and POST form,
  including encoded names and cross-transport repeats. Repeated client_id/redirect_uri and unsafe
  targets stay local; otherwise invalid_request returns to the registered redirect before
  allocation.

- AUTH-32: APP Google/Apple callbacks resolve the verified issuer/subject under the admitted intent.
  Unknown subjects continue only Sign Up; registered subjects continue only Sign In; unusable or
  unfinished Clients, release during the ceremony, revoked consent and deleted provider accounts
  refuse. An in-force subject ban precedes identity lookup for Sign In, Sign Up and linking. A
  missing Client behind an identity produces HTTP 500 and one FATAL event without exposing the
  subject or clearing Auth continuity. Refused callbacks create no Flow, pending Client, external
  identity or Root Session and record no authentication evidence. See
  [identity binding](../../adr/identity-resolution-and-credential-binding.md) and
  [enforcement](../../adr/unified-enforcement.md).

- AUTH-33: Visa APP/ORG authorization starts share `OidcAuthorizationStart` and the request-size,
  rate-limit and request-error concerns; each realm controller declares its own surface, session
  token class, resource type, Auth host and sentry route. The public start may create only the
  host-local Rails session marker used to bind the Auth admission handoff. It issues no OP or Auth
  credential cookie and performs no preference write. See
  [Visa OP boundary](../../adr/visa-op-host.md).

- AUTH-34: Visa APP/ORG `/oauth/authorize` accepts validated GET/POST starts only. It rejects HEAD,
  known result/cancellation/switch/continuation fields, repeated recognized parameters, invalid
  clients or redirects, profile-incompatible response types, profile-incompatible PKCE fields,
  missing `state`/`nonce` and oversize input before transaction allocation. Code-profile clients
  require PKCE S256; the two registered Base clients use `id_token` without PKCE. `prompt=none`
  returns `login_required` without silent SSO; valid Code-profile starts persist one pending
  transaction and admission binding, then return 303 through Jump to that realm's Auth sign-in
  sentry. The Base `id_token` start currently returns 503 before allocation because issuance is not
  complete. App `prompt=create` remains recorded but uses sign-in; Org `prompt=create` is refused.
  Auth sentries/credential ceremonies and Visa result, cancellation and switch endpoints remain
  unavailable, so current routes issue neither an authorization code nor a front-channel ID Token.
  See [authorization request profile](../../adr/oidc-authorization-request-profile.md) and
  [continuation protocol](../../adr/sign-in-path-continuation-protocol.md).

- AUTH-35: Auth/Visa APP/ORG browser HTML canonicalizes missing region on GET/HEAD before rendering,
  retaining origin, path and valid supplied context. Explicit `jp`/`us` remain selected. Visa roots
  issue no cookies and protocol endpoints retain their existing transport exemptions. See
  [request context](../architecture/preference.md#request-context-parameters).

- AUTH-36: APP email and telephone sign-up issuance and resend retain the newly committed OTP
  generation when the delivery queue refuses it or the SMS channel is suspended. The browser
  receives an unavailable response and can cancel the active attempt; queue acceptance is not
  treated as proof of delivery.
- AUTH-37: APP Email and Telephone sign-up OTP resend and verification do not turn an unregistered
  internal result into a routine invalid-code response; an unsupported result fails explicitly.
- AUTH-38: APP Google/Apple social L1/L2 guidance is shown only after the provider identity and
  callback state/nonce match the admitted entry. The HTTP 400 page starts a fresh Auth sign-in entry
  using normalized `ri` only, clears prior Auth continuity and reuses no callback state or evidence.
  Unverified callbacks, blocked/released/unfinished identities and other provider errors keep the
  generic refusal; OTP entry never discloses social registration status.
- AUTH-39: APP/ORG OIDC Sign In and APP OIDC Sign Up refuse a clean first-entry page reload with
  HTTP 409 after the admitted ceremony has progressed through authentication evidence, Email OTP
  issuance, or an APP sign-up Flow. APP Email refuses a return to the earlier address page after OTP
  issuance even before a SignInFlow exists, while its current verification page and explicit resend
  remain usable. APP Secret refuses a same-page GET after successful evidence. These refusals
  preserve persisted and browser session state and omit authentication cookies and DBSC headers. A
  new admission reference and a forward request continue to be evaluated against their current
  binding and phase. See `two.md` §10.4/§10.6/§10.8 and `one.md` AC-51.
- AUTH-40: APP Google/Apple Sign Up provider POSTs create neither a `ClientSignUpFlow` nor Auth
  authentication evidence. Back returns to the first page with Cancel, Switch and the available
  methods; a new provider POST replaces the current browser's provider/state/nonce and consumes its
  prior callback state. Only a verified successful callback can create and advance the Flow, under
  Admission Binding then Ceremony locks. A callback refuses after a prior Email, Telephone or social
  Flow, after an earlier Cancel, or when callback state/provider/admission no longer matches. Two
  callbacks for one state produce at most one Flow. Current checks cover sequential provider restart
  and both provider entry paths; separate stale signed-cookie generation races remain under review.
  App Google/Apple Sign In and Sign Up both keep Switch available before the verified callback is
  accepted. Current Base FAPI callback acceptance and Visa Switch share the parent, binding and
  ceremony lock order. If Switch wins, the old callback leaves the new browser session and admission
  untouched. See `two.md` §10.7 and `one.md` R-AU-49.
- AUTH-41: When APP/ORG Sign In is unavailable, the entry Sentry returns 503 before curfew handling
  can cancel an attached, Visa-confirmed and redeemed admission. Immediately before, at and after
  the stored curfew, the binding, admitted ceremony, OIDC transaction, sign-in/sign-up flows and
  browser cookies remain unchanged. With Sign In available, curfew cancellation retains its existing
  behavior. See `test/integration/acceptance_wu29_sign_entry_sentry_blocked_test.rb` and
  `test/integration/admission_curfew_test.rb`. These are historical references. App now uses PAR and
  the legacy Sentry route was removed. Current tests cover
  [App passkey availability](../../test/controllers/auth/app/passkey_challenge_availability_test.rb)
  and [admission curfew boundaries](../../test/values/admission_curfew_value_test.rb).
- The former AUTH-42 Base/Core/Warp/Palm RP root and Dashboard requirements were retired with those
  local Access surfaces. External RP owners retain responsibility for their own root, callback, and
  session behavior.

- AUTH-43: Retained APP/ORG token and ceremony evidence distinguishes `ABSENT` from `RECORDED`,
  including a recorded false verification result. Missing or unknown evidence state never grants
  authority. Verification records state and proof together; ceremony cancellation, expiry and
  revocation preserve recorded history. Token evidence consumption or revocation clears state and
  flags atomically without changing the root token's status or deadline. Existing binding,
  freshness, current-policy and one-shot checks still apply, and registration proof grants no
  ordinary step-up freshness. See the
  [approved evidence-state amendment](../../adr/step-up-authentication-redesign.md#explicit-retained-evidence-state-2026-11-12).
- AUTH-44: Base APP/ORG RP step-up state transitions and audit delivery attempts are not deleted as
  a side effect of deleting their parent state or outbox. Parent deletion is refused while child
  history exists at both the Active Record and PostgreSQL boundaries. See the
  [database consistency work order](../../plans/2026-11-14-database-consistency-zero-work-order.md)
  and [history-retention tests](../../test/models/rp_step_up_history_retention_test.rb).
- AUTH-45: Visa authorization follows the registered client profile: non-Base clients use Code with
  PKCE S256; `base-app-ww` and `base-org-ww` use `response_type=id_token` without PKCE for
  sign-in/sign-up and require `state` and `nonce`. Base responses contain only `iss`, `sub`, `aud`,
  `exp`, `iat`, `auth_time`, `nonce`, `jti`, `sid`, `acr`, and `amr`; their ID Token expires within
  two minutes, carries a unique one-use `jti`, and returns through Jump within its 2,048-character
  destination and 4,096-character `rt` limits. The RP consumes the `jti` once and immediately
  redirects to a clean callback URL with `no-store` and `no-referrer`. Base does not call the Token
  Endpoint for sign-in/sign-up; Discovery continues to advertise Code only. See the
  [Base front-channel profile](../../adr/oidc-authorization-code-only-implicit-and-hybrid-non-adoption.md)
  and [OIDC request profile](../../adr/oidc-authorization-request-profile.md).

- AUTH-46: Visa App and Org advertise RFC 7662 introspection with private-key JWT authentication.
  Both endpoints return token facts only to the issuing client's authenticated RP and refuse
  inactive authority on the realm's writer. Unknown, foreign and inactive tokens share the same
  non-cacheable response. See [Visa introspection](../../specs/visa-token-introspection/spec.md).

- AUTH-47: APP Settings Passkey cancellation requires the same live browser-bound enrollment,
  discards its candidate and enrollment under the enrollment lock, clears the session binding, and
  returns a 303 access-denied result to the Base App relying party. Missing, expired and repeated
  cancellation requests refuse explicitly. See the
  [Auth passkey enrollment transition](../mermaid/idp-state-machine-transition-inventory.md#idp-client-passkey-ceremony).

- AUTH-48: Visa APP/ORG have no standalone browser token status or refresh routes. APP OIDC logout
  GET stages the request without refreshing a missing access cookie. The confirmation POST
  revalidates any replacement root before stopping authority. ORG retains its entry-time session
  resolution. A Base RP hint for the same device remains valid across root rotation. Reuse detection
  and binding checks remain enforced, and `POST /dbsc/session` remains the browser's device-key
  registration and bound-cookie renewal endpoint. See [DBSC architecture](../architecture/dbsc.md).

- AUTH-49: Visa APP/ORG return directly with HTTP 303 and the original OIDC state to an exactly
  matched, registered `post_logout_redirect_uri`, without Jump or a first-party/external branch. An
  unregistered URI is refused without redirecting. See the
  [OIDC RP scope decision](../../adr/oidc-rp-scope-umaxica-tlds-only.md).

- AUTH-50: After the user approves the App step-up passkey prompt, Auth submits the assertion once
  to its own origin using the Rails form and its authenticity token. On successful verification, the
  browser follows Auth's HTTP 303 to the Visa completion page. Cancelling the passkey prompt leaves
  the App method screen available without submitting an assertion.
- AUTH-51: APP Email sign-in, APP Email/Telephone sign-up, first-method Email enrollment, and Base
  App Step-Up Email OTP ceremonies allow at most three resends after the initial issue. A resend
  consumes one slot atomically with admission under the owning row lock; delivery refusal does not
  restore it. The 30-second cooldown and five verification-failure limit remain independent, and a
  resend never resets verification failures. An exhausted ceremony refuses another resend, hides
  internal counter values, and offers a new-ceremony path. See the
  [resend-limit backlog](../backlog/2026-11-29-otp-resend-count-limit.md).
- AUTH-52: Visa authorization reuses an eligible active same-realm root for an interactive request
  from a registered same-site client only when `prompt` is omitted and the client, scope, and
  authentication-context requirements are satisfied. `prompt=login`, an unmet step-up/`acr`
  requirement, exceeded `max_age`, or an unusable root continues through Auth; `prompt=none`
  behavior remains unchanged. See the
  [root-login boundary](../../adr/base-auth-ceremony-and-seven-rp-boundary.md) and
  [Visa session matrix](../backlog/2026-12-01-visa-rp-session-state-matrix.md).

Sources:
[authentication contract](../../.agents/harnesses/rules/generic/authentication-boundaries.mdc),
[Auth/Visa authority](../architecture/base-auth-seven-rp-boundary.md). Broader scenarios:
[identity authority regression checklist](../qa/identity-authority-regression-checklist.md).
