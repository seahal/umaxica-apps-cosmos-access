# Base App settings cannot add a sign-in method

Status: open, recorded 2026-12-02. Owner: Access (Auth ceremony and provider proof) with Cockpit
(Base settings, Governance writer). Implementation plan:
[`plans/2026-12-01-access-contact-and-social-link-plan.md`](../../plans/2026-12-01-access-contact-and-social-link-plan.md)
(acceptance items AC-1 to AC-4, all open). Related:
[`2026-11-30-base-app-step-up-contact-addition.md`](../../plans/backlog/2026-11-30-base-app-step-up-contact-addition.md).

## Observed

On 2026-12-02 in development, an App account created by Google sign-up (Google linked, one passkey,
no email or telephone) could not exercise the Google unlink in a browser:

- `https://www.umaxica.app/identity/social/google/edit` refused the unlink after Step-Up with
  `unlink_blocked`. This is correct: Cockpit counts a passkey as a sign-in method only with a
  verified email or telephone, and does not count social bindings, so Google was the account's only
  sign-in method.
- The account had no way to add another method. Cockpit's link entries are behind
  `base_app_google_link_available` and `base_app_apple_link_available`, both off. Telephone
  registration refuses after Step-Up, and there is no email addition.

So the unlink success path, its Turnstile check and its `SOCIAL_UNLINKED` activity entry can be
verified only by tests, not by a person in a browser.

## Wanted

A signed-in Base App user can add, through Access ceremonies, a method that keeps the account
reachable:

1. Google and Apple link (Access link start, provider callback, candidate handoff to Cockpit).
2. Email and telephone contact registration with Access proof and a Governance writer.

Linking Apple alone does not unblock a Google unlink, because the unlink guard does not count social
bindings while Access provider availability is unconfirmed. A browser check of a successful unlink
needs a verified email, or a verified telephone with a passkey.

## Before the split (for reference)

Before `fbc9d138a` (2026-11-12) the monolith served this from the Auth host:
`/settings/google` and `/settings/apple` (`show edit create destroy`). `create` required Step-Up and
started an OmniAuth request with intent `link`; the callback linked through `SocialAuthLinkHandler`.
`destroy` checked stealth Turnstile and Step-Up, refused the last method through
`AuthMethodGuard.can_remove_external_identity?`, deleted the identity row and wrote an `unlinked`
social audit outbox row. Base's `/identity/social_identities` only displayed the status. The split
moved the settings page and writer to Cockpit and left provider proof in Access, which is the
handoff the plan above finishes. The old code is history, not the current contract.

## Done when

- AC-1 to AC-4 of the plan pass, each provider flag enabled independently.
- In development, a Google-only account can add a verified email (or telephone and passkey), then
  unlink Google in a browser, and the activity log shows the unlink.
