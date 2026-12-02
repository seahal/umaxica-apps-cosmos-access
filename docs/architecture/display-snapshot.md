# Base Display Snapshot reader

Base App and Org issue the read-only `__Secure-display-snapshot` projection. Auth and
Visa App and Org look up the corresponding Base realm's public key through its fixed
HTTPS `/.well-known/jwks.json` URL. Access has no Com reader or locally provisioned
snapshot key. No Preference database is queried to render the projection.

The codec accepts only PS256 with protected type `umaxica-display-snapshot+jwt`,
a valid shared Governance kid, the correct realm and canonical Base issuer
(`https://www.umaxica.<realm>`), and audience `urn:umaxica:display-snapshot-reader:<realm>`.
It requires the closed display catalog and exactly 300 seconds of validity with an
exclusive expiry. No identity, authorization, consent, or notification values are
accepted from this projection. Other verifiers enforce their own protected type.

Access caches validated JWKS for 30 seconds. A missed kid triggers one refresh and a
five-second negative cache if still absent. An invalid, unknown, or unavailable snapshot
uses presentation defaults and emits `display_snapshot.verification_fallback` with only
the reason class. An absent cookie uses defaults without a verification failure event.
Valid `ri`, `lx`, `ct`, and `tz` parameters overlay the result for the current request.
