# Base App email registration H3 development keys

Access baseline: `a589af319`. Governance baseline: `0e9fecf4e`. A Rails development runner scanned
credential names in both repositories without displaying values. No names matched the H3, JWE or
dedicated credential-record key patterns.

Two RSA-3072 key pairs were generated with `openssl genpkey`. Each private key stays in its owning
repository under ignored `config/credentials/*.key` with mode 0600. Only the matching public key was
copied to the peer. Governance owns the H3 recipient key. Access owns the Auth credential-record
signing key. The file permissions, Git ignore rules, peer public-only material, and separation of
key pairs were checked.

A Ruby 4.0.9 OpenSSL check exercised RSA-OAEP with SHA-256 and MGF1 SHA-256 in the
Access-to-Governance direction and PS256 signatures in the Auth-to-Governance direction. Both checks
passed. This does not verify JWE processing, application key loading, browser signup or retry/cancel
races. No keys or credentials appear in this evidence.
