# Access: Entry-Screen Redesign Depends on a Preference Split Proposal That Cannot Be Located (2026-11-20)

Owner: Access (`auth`). Status: open, blocked on locating the source proposal.

## Problem

The Auth App sign-in entry (`app/views/auth/app/sign/ins/show.html.erb`) makes the user choose a
method before anything else: passkey, email, secret credential, Google, Apple, a link to sign-up and
Cancel. The owner decided (2026-11-20) to redesign this entry along the "preference split" proposal
recorded in a backlog item.

On 2026-11-20 that proposal could not be found. Searched: `docs/backlog`, `docs/`, `plans/` and
`adr/` of Access, and `docs/backlog` of Governance, Sphere, Press and the Edge repositories. The
nearest item,
[`2026-11-10-access-centered-ceremony-layout.md`](2026-11-10-access-centered-ceremony-layout.md),
covers the layout, not how the entry screen offers sign-in methods.

## Constraint: Google and Apple stay split into sign-up and sign-in

The Google and Apple buttons deliberately lead to separate sign-up and sign-in paths
(`auth_app_social_{google,apple}_registration_path` and
`auth_app_social_{google,apple}_session_path`). Owner, 2026-11-20: the split prevents accidents, so
any entry redesign keeps it and does not merge social sign-up and sign-in into one button.

## Decision: email uses one entry for sign-up and sign-in (owner, 2026-11-20)

Access never tells the user whether an email is registered. With separate email sign-up and sign-in
screens, a user who picks the wrong one gets a code that cannot work, retries, and `EmailOtpPolicy`
locks the contact after 5 failures in 15 minutes. To prevent that accident, email gets one entry:
the user enters the address once, always sees the same "code sent" response, and the server sends a
sign-in code to a registered address and a sign-up code otherwise, so the code the user receives
always works. After verification an existing account finishes and a new one continues to birthdate.
Google and Apple stay split (section above): the provider authenticates the person, so there is no
lock risk, and the split prevents unintended account creation.

## Deferred: screen structure stays as it is for now (owner, 2026-11-20)

Merging the screens needs a large implementation change, so the current structure stays for now:
separate sign-in (`auth/app/sign/ins/show`) and sign-up (`auth/app/sign/ups/show`) screens with
their current method lists. The redesign in
[`2026-11-20-access-responsive-ceremony-design.md`](2026-11-20-access-responsive-ceremony-design.md)
applies the new appearance to these existing screens without changing flows, routes or controllers.
The email single-entry decision above remains the intended direction and is taken up later.

## Next step

- Locate the proposal (another repository, a legacy repository, or not yet written down) and link it
  here, or write it down.
- Until then, do not start the entry-screen redesign. The alternative discussed on 2026-11-20 (one
  identifier field with passkey autofill, identical "code sent" response for existing and new
  accounts to avoid account enumeration) is a candidate only, not a decision.
