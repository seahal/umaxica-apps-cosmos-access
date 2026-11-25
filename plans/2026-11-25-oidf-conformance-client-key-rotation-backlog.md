# Backlog: Rotate the OIDF Conformance Client Keys (not before 2027-01-01)

Status: backlog, proposed 2026-11-25 by the owner in conversation. Not scheduled.

## Why

The development-only conformance clients `oidf-conformance-1` and `oidf-conformance-2`
(`adr/oidc-rp-scope-umaxica-tlds-only.md`, decision 6) sign client assertions and DPoP proofs
with private keys that are handed to the hosted OpenID Conformance Suite
(`https://www.certification.openid.net`) as part of the FAPI 2.0 plan configuration. Once handed
over, the keys are stored outside UMAXICA's control and must be treated as disclosed.

The exposure is bounded: the keys belong only to these two test clients, the clients exist only
outside production while `OIDC_CONFORMANCE_SUITE_ALIAS` is set, and their redirect and
post-logout URIs are fixed to the suite. They are unrelated to Visa's ID Token, access-token and
RP signing keys.

## Trigger

Rotate on or after 2027-01-01, and earlier if any of these happens:

- a suite plan or result containing the configuration is published with "Everything" visibility;
- the conformance work is paused or finished;
- the suite account or the configuration file is suspected to be exposed.

## Work

1. Remove `OIDC_CONFORMANCE_SUITE_ALIAS` from the development credentials while rotating, so the
   clients are not registered with stale keys.
2. Delete the `OIDC_CLIENT_OIDF_CONFORMANCE_1` and `OIDC_CLIENT_OIDF_CONFORMANCE_2` entries from
   `tmp/local_jwt_keysets.json` and restart; the local keyset installer generates new PS256
   RSA-3072 keys.
3. Rebuild the suite configuration file (`tmp/oidf-conformance-fapi2-config.json`, git-ignored)
   from the new keys, have the owner update or replace the suite plan configuration, and delete
   the old file.
4. Restore the alias only when conformance runs resume.
5. Rerun the FAPI 2.0 discovery module and one flow module to confirm the new keys verify.

## Out of scope

- Production certification. A production run needs its own client registration and keys, decided
  separately; the development keys are never reused.
- Rotation of Visa OP signing keys, which follows `docs/runbooks/jwt-key-rotation.md`.

## Acceptance

- The old key IDs no longer verify a client assertion at Visa.
- The suite plan in use is configured only with the new keys.
- The rotation date and new key IDs are recorded in an `evidence/` entry.
