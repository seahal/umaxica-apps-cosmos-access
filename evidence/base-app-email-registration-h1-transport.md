# Base App email registration H1 transport check

Access `d8b0c7d05`. Governance `c8d23bfbb`.

The Governance signup ADR describes a browser GET carrying the H1 JWS. The H1 verifier expects the
email and birthdate claims inside that JWS. This exposes those fields to anyone who can read the
URL. The Base App authentication-method spec requires excluding raw addresses from browser URLs.

A Ruby 4.0.9 OpenSSL exercise used synthetic addresses, a throwaway RSA-3072 key, the existing H1
claim shape and PS256. It then wrapped the JWS with the existing RSA-OAEP-256/A256GCM envelope codec
as an overhead estimate. The H3 protected type used in this estimate is not an H1 wire format. Only
lengths were emitted.

| Email length | Signed-only destination | Encrypted destination |
| ------------ | ----------------------- | --------------------- |
| 24           | 1044                    | 2014                  |
| 100          | 1145                    | 2149                  |
| 254          | 1350                    | 2422                  |

Two encrypted cases exceeded the 2048-character Jump destination ceiling. These measurements exclude
the outer Jump token and do not cover browser behavior. An explicit browser POST with encrypted H1
in the body would avoid the URL limit but requires a transport amendment before implementation.

## Encrypted Jump design selected

Owner selected encrypted H1 through Jump on 2026-11-19. A follow-up Ruby OpenSSL exercise encrypted
the same JSON claim shapes and signed the compact ciphertext with a detached PS256 signature. It
used independent throwaway RSA-3072 keys for signing and encryption and no compression.

| Synthetic email length | Destination with JWE and detached JWS |
| ---------------------- | ------------------------------------- |
| 24                     | 1683                                  |
| 100                    | 1784                                  |
| 254                    | 1989                                  |

All three examples were within 2048 characters. The longest example had 59 characters of margin with
the fixture key ID. Actual configured key IDs, addresses requiring JSON escaping, and the outer Jump
token still need verification. The configured limits remain enforcement points.

A separate development RSA-3072 H1 recipient key was provisioned outside Git. The matching public
key was installed in Access. Permissions, the Git ignore rule and separation from the H3 key were
checked. No key material is recorded in this evidence.

## Development Jump issuer check

With the configured development signing keys, Access `fe3d00a9d` used `BaseAppEmailH1Message.issue`
and `JumpRtIssuer.call` in `direnv exec . bin/rails runner`. The 254-character synthetic address
yielded a 1997-character ASCII destination and a 3578-byte Jump token. Both limits passed. Browser
gateway traversal was not exercised. A separate cross-repository runner check decrypted the same
claim shape and rejected a modified ciphertext using the Auth public key as a test JWKS source.
