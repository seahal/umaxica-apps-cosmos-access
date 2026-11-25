# App social sign-in shows a generic refusal when Governance answers not_active

Status: Pending. Handling undecided on 2026-11-25. No code or configuration was changed.

## Observed

- In development at `auth.umaxica.app`, a Google sign-in returned to
  `GET /social/google/callback` and Access responded 400 with the Japanese UI text
  “この操作はできません” (“This action is unavailable”). A reload of the same callback URL also
  returned 400 because the callback state had already been consumed.
- The OmniAuth middleware consumed the state and completed the provider exchange. The controller
  resolved the admission with intent `login`.
- Governance (`umaxica-apps-cosmos-cockpit`) received `social_authentication`, created the proof
  receipt, and found no effective `ClientExternalIdentity` binding for the Google issuer and
  subject. It answered `not_active`.
- `Auth::App::BaseAppGoogleCallbacksController#complete_sign_in` treats any result other than
  `verified` as `refuse`, which renders the generic `operation_unavailable` text with status 400.
  Access logs no refusal reason.

## Problem

A person who has not registered, and has just proven ownership of the Google account, gets an
unexplained refusal with no route to sign-up.

Governance's `not_active` does not mean only "unregistered". In
`ClientAuthenticationProofCommitter` it also covers a released binding, a client whose
`sign_in_allowed?` is false, a withdrawal in progress and an expired proof. Access therefore
cannot claim that the account is unregistered.

## Options under consideration

1. Access-only change. Render a server-rendered page for `not_active` with copy that holds for
   every cause, for example "No account available for this Google account; new users can sign
   up", and link to sign-up. Contract unchanged.
2. Cross-repository change. Governance returns a distinct result for "no binding", and Access
   guides only that case to sign-up. This changes the Access–Governance contract and needs a
   decision on which account states may be disclosed to a person authenticated only by the
   provider.

Either option should make the refusal reason observable in Access logs without recording
provider subjects or tokens. Apple uses the same callback controller and shares this behavior.

## Checklist discrepancy

`docs/checklists/authentication.md` AUTH-38 says the HTTP 400 page starts a fresh Auth sign-in
entry using normalized `ri` only. The current `refuse` renders only the plain-text
`operation_unavailable` copy with no route onward. Resolve this together with the options above.

## Decision needed

Choose between the options, including what may be disclosed about account state, before
implementation.
