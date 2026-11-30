# Base App contact and social linking through Access

Status: plan only, dated 2026-12-01. No endpoint, flag, credential, or data change is authorized by
this plan. Scope is signed-in Base App settings. Exclude bootstrap, sign-in, sign-up, and Org.

## Authority and checkout boundaries

Read the contact-registration proposal in Cockpit with its 2026-11-13 owner supersession. The copy
under Access's `specs/op-mediated-step-up/contracts/` does not include that supersession. Use the
accepted decision from the task and the Cockpit copy: Access owns proof, and Governance owns contact
records through a separately accepted writer contract. The older proposal is useful for failure and
recovery cases, not for selecting the production owner or reviving local OTP. Access's telephone
signup route is not a signed-in settings API.

Base authenticates its own RP session, checks policy and CSRF, and binds navigation to that session
and browser. Access validates ceremony admission and provider proof. A verified proof is not
permission to write a contact or social identity. The authoritative writer rechecks authorization,
live Step-Up and the exact operation before committing. Neither the browser nor a return URL selects
the authoritative actor, realm, RP session, or result.

## Cockpit entry points and gaps

| Operation              | Existing                                                                                                                                                                                                                                                         | Required addition                                                                                                                                                                                                                                          |
| ---------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Telephone registration | Identity `resources :telephones` and `TelephonesController`. Inertia telephone index shows `add_unavailable_message`. `new/create` refuse after policy and the declared `settings_telephone` check.                                                              | Add an Inertia registration entry once the owner contract exists. Supply a server-generated start action, availability, and return link. Add a scoped return/confirmation resource if needed for an opaque result. Keep number entry and OTP UI on Access. |
| Telephone unlink       | Owned `show` renders the generic Inertia credential detail. `edit/update/destroy` refuse after policy and declared Step-Up. No live unlink confirmation/action props.                                                                                            | Use an owned-target confirmation with localized label, masked target, availability, and a server-generated DELETE action. Bind the resulting handoff to that target. Do not enable number editing as a side effect of enabling unlink.                     |
| Google link            | Inertia `base/app/identity/social/show` supplies `link` props: action, provider, label, available, unavailable reason. `Identity::Social::StartsController#create` starts the attempt. Preparation and completion have GET/POST routes and standalone ERB forms. | Keep the existing UI and transport. Close the Access-to-candidate gap with deployed end-to-end evidence. No new provider-secret, token, or result props in Inertia.                                                                                        |
| Apple link             | Same provider-detail route, props and handoff controllers, with an independent provider flag.                                                                                                                                                                    | Same integration work, independently verified with Apple credentials and callback behavior.                                                                                                                                                                |

For social preparation the standalone form carries a signed `link_challenge`; the reply is a sealed
`link_handoff`. Completion uses the bound `flow_id`, `flow_version` and POST-only `result_ref`. Only
display data and generated actions belong in Inertia props. Keep
`TelephonesController#new/create/edit/update/destroy` unavailable until the applicable Access
contract is implemented and verified. Do not restore a Cockpit OTP or direct contact writer.

## Access contracts

### Telephone registration and unlink (proposed)

Use APP-only resourceful routes under Auth settings, separate from signup. Proposed endpoints below
are design inputs, not existing routes or accepted wire formats.

| Operation             | Endpoint and request                                                                                                                                                                  | Response and state                                                                                                                                                                                                                                                               |
| --------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Begin registration    | GET `/settings/telephone/registration/new` shows a bound form. POST `/settings/telephone/registration` takes authenticated admission and a number, normalized by Access.              | Creates an expiring ceremony and issues a generation after delivery admission. Redirect to its read-only challenge page without carrying the number in the URL.                                                                                                                  |
| Resend and verify     | POST to nested singular `delivery` with ceremony binding and expected generation. POST to nested singular `verification` with binding, expected generation and submitted code.        | Resend supersedes the older generation without resetting the aggregate attempt budget. Verify yields a verified receipt for the current generation, or an explicit invalid, expired, or rate-limited result.                                                                     |
| Finalize registration | POST to nested singular `completion` with ceremony binding and server-generated operation reference.                                                                                  | Governance commits contact, audit, and a durable, unique operation outcome together. Only confirmed commit yields success. Return an opaque, browser-bound result and 303 to an allowlisted Cockpit return path.                                                                 |
| Unlink                | GET `/settings/telephone/unlink/new` displays a bound confirmation. POST `/settings/telephone/unlink` takes authenticated admission, owned contact reference and operation reference. | No OTP to the number being removed. Require live authorization and record committed unlink plus audit atomically in Governance. Recheck contact eligibility and last-required-contact policy at commit. Return confirmed success, explicit denial, or unavailable/indeterminate. |

The browser admission must identify the intended operation and, for unlink, the exact resource. Use
`settings_telephone` as the existing Cockpit entry scope. The accepted writer contract must define
its per-operation and resource binding, freshness, consumption and the replay outcome before
shipping. Inventory Step-Up is not itself a mutation grant. Authenticate the Access/Governance
writer channel and bind proof to realm, actor, session, operation, candidate, browser and
generation. Specify the proof encoding and concrete request/response schema with both owners. Keep
safe navigation read-only, and use Rails CSRF for browser POSTs. Protected pages and handoffs are
no-store and no-referrer. For machine endpoints, use the repository's Problem Details contract for
non-protocol errors. Do not put numbers, OTPs or bearer material in URLs or diagnostics.

The accepted limits must explicitly cover start, send/resend cooldown and aggregate caps per
destination and principal, verify attempts per generation and across resends, and completion/unlink
per actor/session with an IP abuse ceiling. Evaluate before spend or mutation and fail closed if
required enforcement is unavailable. Use the existing signup limiter profiles as comparison, not as
assumed settings limits. Set numerical limits and expiry in the owner contract before enabling; test
just below, at and above each boundary, including shared counters across resend and tabs.

Track issued, verified, terminal expiry/cancellation and completion without treating OP consumption
as proof of a Governance commit. A confirmed writer receipt is the authority for success. An exact
retry returns the recorded outcome, a conflicting retry is denied, and a lost commit acknowledgement
is resolved from a fresh writer connection before retrying any mutation. Specify receipt uniqueness,
retention, lock order, and rollback before implementing. Delivery runs outside commit locks. No
legacy writer may bypass that contract.

### Google and Apple link (existing handoff to finish and verify)

- Cockpit's POST start takes a provider and validates live `settings_social_link`. It redirects with
  the opaque flow ID and version to Access GET `/social/link_start`. Access POST
  `/social/link_start` generates the signed challenge, which Cockpit validates in preparation
  against the current attempt and session. Access GET/POST `/social/link_handoff` displays and
  accepts the sealed handoff. Admission binds the RP attempt and provider to an Access browser.
- Access already has `SettingsSocialLinkOauth` middleware and provider-specific callbacks
  `GET /social/google/callback` and `GET /social/apple/callback`. The fallback Rails callbacks are
  not evidence of a working link path. Test the middleware on the real APP HTTPS host. It must
  verify the provider response against the admitted state, nonce, PKCE, issuer, audience and
  signature, reject a mismatched browser or provider, and forward a bounded candidate or refusal to
  Cockpit's existing authenticated ingress. The `settings_social_link_candidate` operation binds
  attempt reference, subject, provider and outcome, with provider issuer, subject and audience only
  for verified proof. Access verifies the response outcome and flow ID before using the returned
  flow version to redirect to Cockpit. Use issuer and subject, never email matching. Cockpit
  completion must recheck attempt, version, session, browser and writer-side Step-Up before
  committing. No sign-in session or signup is created.
- Retain the observed 60-second signed start-message ceiling and 10-minute Cockpit attempt lifetime.
  These are expiry bounds, not rate limits. Inventory effective start, admission, callback and
  completion throttles on both hosts. If coverage is missing, specify and test per-actor/session and
  per-IP budgets before opening the flag. A late callback, duplicate candidate, cancellation or
  completion retry must not resurrect a terminal attempt or create a second identity.

## Operator sequence

1. Keep both Cockpit flags off. In staging, provision Access Google client ID/secret and Apple
   Services ID, team ID, key ID and private key. Register exact staging HTTPS Auth redirect URIs at
   the callback paths above and configure the production equivalents separately. Confirm the
   strategy's Apple code/query mode against the actual provider registration and granted scopes.
   Check Access gates `social_ceremony_app_google` and `social_ceremony_app_apple` independently of
   Cockpit link flags. Check RP/Access peer signing and envelope keys, host restrictions, and key
   rotation. No credentials in evidence.
2. For telephone, configure the staging SMS sender/provider, delivery quota, approved test
   destinations and the authenticated Governance writer integration. Verify refusals before
   onboarding real destinations. Keep telephone mutations unavailable while any owner contract,
   proof, recovery or limit is incomplete.
3. Enable `base_app_google_link_available` and `base_app_apple_link_available` independently,
   staging first, only for a constrained test cohort while exercising the complete callback route.
   Confirm real provider round trips and refusal paths before any wider staging or production
   rollout. In production use the same one-provider-at-a-time order, with separately authorized
   activation. Roll back by closing admission for the affected provider and validating the outcome
   of in-flight attempts. Preserve already-linked identities, contact receipts and audit.

## Acceptance before enabling

| ID                      | Proof and durable checklist                                                                                                                                                                                                                                                                                                                                                                                                                  |
| ----------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| AC-1 Telephone register | Add Access and Cockpit request/browser journeys for issue, resend, old generation refusal, verification and commit. Exercise wrong actor/browser/session/scope, CSRF, replay, attempt/rate boundaries, concurrent expiry/resend/revoke, writer rollback and lost commit acknowledgement. Check CONTACT-1, CONTACT-4, CONTACT-5, CONTACT-6 and FLOW-1 through FLOW-6.                                                                         |
| AC-2 Telephone unlink   | Test owned confirmation and successful DELETE, foreign target, no/stale/wrong-scope Step-Up, last-required-contact refusal, concurrent policy change, duplicate/indeterminate result and preservation of audit/history. Check CONTACT-4, CONTACT-7, FLOW-1, FLOW-5, FLOW-6 and the authorization checklist.                                                                                                                                  |
| AC-3 Google link        | Extend Access `settings_social_link_browser_test.rb` and Cockpit `base_app_social_link_completion_test.rb` plus issuer/finalizer tests. Exercise provider-off, missing credentials, wrong issuer/audience/provider/browser, collision, expiry, cancellation, replay and exact-once success. Prove real staging callback and refusal with the flag independently controlled. Check FLOW-1 through FLOW-6 and third-party button requirements. |
| AC-4 Apple link         | Same coverage independently, including Apple callback mode, signature/nonce checks, missing key and an account with no usable email claim. Confirm the existing Apple button and real staging callback without enabling Google. Check FLOW-1 through FLOW-6 and third-party button requirements.                                                                                                                                             |

Add lasting signed-in link criteria to the flow checklist when delivering the integration; the
existing APP social signup checklist is not evidence for settings linking. Reconcile the affected
state inventory and operational runbooks with the delivered behavior. All four acceptance items
remain open.
