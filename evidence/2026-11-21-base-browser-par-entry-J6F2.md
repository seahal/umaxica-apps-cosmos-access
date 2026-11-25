# Live Base App and Org authorization entry

On 2026-11-21 JST, Access HEAD was `45da73da328fab460cb992fb4fde264fdab44f31` and Governance HEAD
was `bbd6a43936df8b1ce24154a423e05fbe6e5961ee`. Both development trees contained unrelated edits.

The probe opened each Base `/sign?ri=jp` in a separate fresh Chromium context and submitted the
existing continue form. Base returned 200 on GET and 303 on POST in both realms. The Access log
confirmed `POST /oauth/par` returned 201 in each realm. Visa App returned 303 on
`GET /oauth/authorize`. Visa Org returned two 303 responses on that path, including its browser
bootstrap. The Auth sign-in entry returned 200 for both realms.

The probe ended at Auth before supplying credentials. It establishes browser entry and server-side
PAR interoperability for both Base registrations. Credential completion, callback, session
establishment, and logout were outside this probe.

## App registration entry

A separate Chromium session on development Access HEAD `9f677b75fcb9a23c758200ac6ce76016969660cc`
followed Base sign-in to Auth, submitted the existing sign-up toggle, returned to Base, and
submitted Continue again. Auth responded 200 at `/sign/up`. The Email and telephone links and the
Google and Apple registration buttons were all visible. The probe ended on the method chooser before
sending a message, contacting a provider, or creating an account.
