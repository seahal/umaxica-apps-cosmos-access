# Org passkey sign-in and sign-out in Chromium

Access `eda79a9a2` and Governance `264e85520`. Both development worktrees
contained unrelated edits. Headless Chromium used a disposable virtual
authenticator and a dedicated local development Operator with two
distinct discoverable ES256 credentials. No feature flags were changed.

The existing development seed task created both public credentials but
not the signed credential records required by Governance lookup. Auth
returned 400 at passkey verification with reason `credential_refused`
and stage `credential_lookup`. A temporary verification fixture used
the existing Access development signer, the registered public JWKS,
and the Governance registration writer. Governance validated the
signature before storing both public records. Each write had a
distinct audit reference. The Org record held a single base64url
encoding of the COSE public key. The fixture did not change credentials
files, routes, or runtime authentication checks. Temporary diagnostics
were removed from the worktree.

The final Chromium document navigation recorded:

| Stage | Result |
| --- | --- |
| Base sign form POST | 303 |
| Auth passkey verification POST | 303 |
| Visa authorization result GET | 303 |
| Base OIDC callback | 303 to `/dashboard` |
| Protected Base dashboard | 200 after the selector; RP session cookie present |
| Base logout initiation | 303 |
| Visa logout confirmation page | 200, confirmation control visible |
| Visa logout confirmation POST | 303 |
| Base logout completion | 200 after the callback redirect |
| Protected dashboard after logout | 303 to `/sign`; RP session cookie absent |

The ordinary Org login did not encounter the session limit. At
`308af3589`, Auth Org `GET /sign/up` and its sentry were guide routes.
The registration view linked to recruitment and offered no
self-service Operator creation. The signed development fixture proves
that a provisioned Operator can sign in. Production onboarding was not
exercised and no registration route was added.
