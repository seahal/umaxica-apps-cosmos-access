# Base App email registration H3 size check

Access revision `b93308a51`. Governance revision `8e52355e5`. The size measurement ran offline with
Ruby's JSON, Base64 and OpenSSL libraries (`ruby -rjson -rbase64 -ropenssl`). It generated a
throwaway RSA-3072 key in memory and signed both layers with PS256. No application key or user
credential was read, and only lengths were printed.

The outer JWT uses the Governance H3 claim shape and the experiment adds a compact, independently
signed record as `crd`. The inner claims use the credential-record fields described in the Access
ownership ADR. The measured destination starts at
`https://www.umaxica.app/registration/credential?h=`. The encoded destination is ASCII, so its byte
count equals the UTF-16 code unit count checked by the Jump issuer.

| Synthetic credential ID bytes | Synthetic public key bytes | Signed record bytes | Destination without record | Destination with record |
| ----------------------------- | -------------------------- | ------------------- | -------------------------- | ----------------------- |
| 16                            | 77                         | 904                 | 1349                       | 2566                    |
| 32                            | 91                         | 958                 | 1402                       | 2692                    |
| 64                            | 91                         | 1015                | 1460                       | 2825                    |
| 128                           | 294                        | 1488                | 1933                       | 3929                    |

The four nested-record cases exceed the issuer's 2048-unit destination limit before any outer Jump
RT or encryption overhead. This is a format measurement using synthetic byte lengths. Actual
authenticators, real browser navigation and external delivery remain unverified. Email H3's
transport contract remains subject to owner decision.
