# Suggest the sign-up method on the next App sign-in

Status: Pending. Idea raised by the owner on 2026-11-25. No design or code yet.

## Idea

After a person signs up, the browser remembers which method was used (for example Google, Apple,
Email or Telephone) as an affinity. On the next App Sign In page, Access shows that method
first, for example "Sign in with Google", so the person goes straight to sign-in instead of
choosing among every method or starting sign-up again.

## Context

- `docs/backlog/2026-11-20-sign-up-to-sign-in-transition.md` covers the separate sign-in that
  follows account creation. This entry covers later visits: making a returning person's
  sign-in a single obvious choice.
- On 2026-11-25 a Google sign-up completed in Governance, while the follow-on sign-in was
  interrupted. A remembered method would have pointed the person back to Google sign-in
  instead of sign-up.
- `adr/preference-scope-and-browser-persistent-state-separation.md` and
  `adr/preference-soft-bubble-doctrine.md` already discuss affinity and browser-persistent state;
  the design should start from them.

## Questions to settle

- Owner and surface: which surface writes the affinity (Auth at sign-up completion, or after a
  successful sign-in) and which reads it. It must stay inside the App Auth surface boundary.
- Storage: a browser-persistent value with no account identifier, provider subject or email.
  Only the method name is needed.
- Disclosure: on a shared device, showing the remembered method reveals that someone here
  registered with it. Decide whether that is acceptable and how a person clears it.
- Update and expiry: whether a successful sign-in with another method replaces it, and how
  long it lasts.
- Presentation: the remembered method is a suggestion. Every other method stays available, and
  the page must not imply that an account exists.
