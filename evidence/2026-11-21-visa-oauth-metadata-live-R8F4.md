# Visa OAuth authorization server metadata in development

Access HEAD was `1675147453f9fad8e86606e313691de6ed359b23` and the development worktree contained
unrelated changes. The reference checkout was `cd7d2bd2be3dd8b6770a3ccdab9e1d3e95736201` with
installed `openid-client` 6.9.0.

On 2026-11-21 JST a Node.js probe invoked the unmodified library's
`discovery(issuer, "metadata-probe", undefined, undefined, { algorithm: "oauth2", timeout: 8 })`
against both live development Visa issuers. Both completed and returned an exact issuer match,
mandatory PAR, and `private_key_jwt` among the token endpoint authentication methods. The
unauthenticated discovery probe exercised metadata retrieval alone. Interactive sign-in, token
refresh, and sign-out require separate verification.

## Local client assertion check

On the same reference checkout, a Node.js probe used the installed library's
`randomDPoPKeyPair("PS256")` to generate a disposable RSA key and passed its private key to
`PrivateKeyJwt`. The unmodified assertion generator produced PS256, the issuer URL as a string
audience, equal issuer and subject claims, and `jti`, `iat` and `exp`. The payload contained no
`typ` member. The probe inspected the generated assertion locally and did not send it to Visa.
Signature acceptance with a registered client remains unverified.
