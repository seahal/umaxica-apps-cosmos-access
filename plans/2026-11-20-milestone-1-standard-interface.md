# Milestone 1 — Standard Interface Complete (2026-11-20)

Owner decision (2026-11-20). Reaching this milestone means Visa's external interface is finished:
from then on work is internal extension behind a stable, standard contract
(`adr/standards-only-op-and-library-based-rps.md`).

## Exit criteria (all must hold)

1. **Reference RP works unpatched.** `umaxica-apps-mock-oidc` (`openid-client`) completes sign-in,
   refresh and sign-out against Visa (App realm) with the library used as published: no patches, no
   monkey-patching, no custom hooks or request rewriting, no Umaxica-specific parameters.
   Discovery-driven configuration only.
2. **Certification plans pass.** On a staging environment, the OpenID conformance suite passes:
   - FAPI 2.0 Security Profile Final, OP, OpenID Connect variant, `private_key_jwt` + DPoP;
   - the OIDC OP plans that apply to a PAR- and DPoP-only OP (Config OP for discovery; the OIDC
     checks run inside the FAPI2 plan's OpenID Connect variant);
   - RP-Initiated Logout and Back-Channel Logout OP plans, if Back-Channel Logout is in scope by
     then (owner to confirm). OAuth 2.0 behaviour is covered by these plans; there is no separate
     OAuth certification.
3. **No open finding from the gap review blocks 1 or 2.**
   `plans/2026-11-20-fapi-oidc-conformance-gap-review.md`: A1-A8 resolved, RFC 8414 metadata served,
   discovery advertises only what Visa enforces.

## In scope

Visa App realm as OP; Auth screens only as far as the conformance flows need them (sign-in with a
test account, consent if required by the plans, sign-out); Base as the first-party RP must keep
working.

## Out of scope for Milestone 1

Org realm, two-step, avatar selection, consent beyond what the plans require, enterprise
capabilities, global-scale work, trust and safety. Base RP certification is optional (recommended
afterwards, because the shared Ruby RP client depends on it).

## Path

1. Finish the FAPI work orders (`plans/2026-11-20-fapi-conformance-work-orders.md`): A1, A8, A3
   tonight; then A4/A5 (PAR only, silent authorization for every RP), A7 (no public clients), RFC
   8414 metadata, discovery consistency.
2. Run `umaxica-apps-mock-oidc` against Visa locally after each step; record every place the library
   needed a workaround and remove the cause in Visa.
3. Define staging (owner) and run the conformance suite there with 3072-bit client keys
   (`docs/runbooks/jwt-key-rotation.md`, conformance note).
4. Fix suite failures, repeat until the plans pass, keep the results as evidence.

## Open decisions for the owner

- Staging environment definition.
- Whether Back-Channel Logout is part of Milestone 1 (it is deferred today).
- Whether the conformance flows may use a dedicated test client registration and test account.
