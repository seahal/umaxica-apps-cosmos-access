# Base App to Auth passkey navigation

Access baseline `eaa6d6598` plus this change. Governance `ff498a477`. Local host loopback requests
used the configured HTTPS host names, a temporary cookie jar per host, the issued CSRF form value
and top-level Fetch Metadata. Only host, path and status are recorded.

| Host     | Request                                                 | Status                                 |
| -------- | ------------------------------------------------------- | -------------------------------------- |
| Base App | GET and POST /sign                                      | 200, 303                               |
| Visa App | GET /oauth/authorize and GET /oauth/authorize/bootstrap | 303, 303                               |
| Auth App | GET /ceremony_bindings                                  | 303                                    |
| Visa App | GET /ceremony_bindings/[redacted]/confirmation          | 302 for region normalization, then 303 |
| Auth App | GET /ceremony_bindings and GET /sign/in/passkey         | 303, 200                               |

The schema-restored development database lacked the OIDC transaction status rows. The existing
reference-catalog API restored App's transaction, admission and ceremony statuses. The seed list now
includes the catalogs for schema-restored databases. The confirmation controller uses the route's
path parameter and refuses a second copy in the query string.

This trace uses HTTP requests against the running Rails servers. It ends before a passkey assertion
is submitted and does not establish sign-in completion, sign-up or a live token exchange.
