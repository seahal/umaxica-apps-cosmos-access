# Development sign-flow viewer TLS check

On 2026-11-21 JST local Access HEAD was `9ee59d6c9766582c89132fbe6e47513fa7c62dd9` and Governance
HEAD was `a2d9ad6e521c98eac0eaa91397e7dfe588689a2a`. The working trees included unrelated edits.
This probe measured public development HTTPS and did not establish a link between the checkout
revisions and the edge configuration.

Using curl, pinned each HTTPS request to one TLS version with `--tlsv1.2 --tls-max 1.2` or
`--tlsv1.3 --tls-max 1.3`. Default certificate verification remained enabled.

| App and Org hosts       | TLS 1.2 only           | TLS 1.3 only                                 |
| ----------------------- | ---------------------- | -------------------------------------------- |
| Visa (OIDC Discovery)   | Protocol-version alert | HTTP 200, certificate verification succeeded |
| Auth (direct GET /sign) | Protocol-version alert | HTTP 404, certificate verification succeeded |
| Base (GET /sign)        | Protocol-version alert | HTTP 200, certificate verification succeeded |

The Auth 404 followed successful TLS negotiation and does not test admission. The probe covered the
development viewer connection only. The CloudFront deployment, origin connection, private
backchannel and cache isolation remain separate acceptance checks under the TLS backlog.
