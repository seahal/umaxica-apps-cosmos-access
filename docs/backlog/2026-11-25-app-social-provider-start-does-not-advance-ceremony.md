# App social provider start does not advance the sign-in ceremony

Status: Pending. Raised on 2026-11-25. No code or documentation was changed.

## Observed

- In development, App Sign In went `/sign/in` 200, then the Google account chooser, then
  `GET /social/google/callback` 400 (Governance answered `not_active`). Back to `/sign/in` and
  three reloads all returned 200.
- The owner expected that once the browser had gone past the social login screen, the ceremony
  state machine would have advanced, and that Back and reload would be refused.

## Current behavior and contract

- `BaseAppGoogleRegistrationOauth::RegistrationPhases#request_phase` and `#claim_provider_start!`
  only check that the ceremony is `admitted`. They store the provider state, nonce and PKCE
  verifier and write no ceremony transition.
- Return refusal depends on `authentication_evidence_recorded?`, which becomes true only after a
  verified callback calls `record_authentication_evidence!`. A refused callback writes nothing,
  so the ceremony stays `admitted` and `/sign/in` stays usable.
- `docs/checklists/authentication.md` AUTH-39 refuses a first-entry reload with 409 only after
  authentication evidence, Email OTP issuance or an App sign-up Flow. AUTH-40 states that
  Google/Apple provider POSTs create neither a Flow nor evidence, and that Back returns to the first
  page with Cancel, Switch and the available methods.
- The code matches the checklist. The owner's expectation does not. The owner recalls an earlier
  behavior where Back was refused after provider start; whether that came from the removed
  `app/controllers/concerns/social_auth.rb` era or from the post-evidence path is unconfirmed.

## Decision needed

Decide whether provider start (or a refused provider callback) should be durable progress that
blocks Back and reload. Changing it affects AUTH-39/AUTH-40, the
`idp-client-auth-ceremony-session` diagram and inventory, the Switch and Cancel rules before
evidence, and the 2026-11-22 evidence that records Back as 200 by design. Also confirm the
post-evidence path, where Back after a successful callback is expected to be refused, in a browser.
