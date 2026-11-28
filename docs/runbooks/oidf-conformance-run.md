# OpenID Conformance Suite Run (Development)

> **Status: unverified draft (2026-11-25).** Written from the first run recorded in
> `evidence/2026-11-25-oidf-conformance-run-K7Q2.md`. Steps 3 to 5 (test account, Turnstile test
> keys, sign-in during flows) have not been executed end to end yet. Update this runbook after the
> first complete run.

## Scope and trigger

Runs the hosted OpenID Conformance Suite (`https://www.certification.openid.net`) against the
development Visa App OP (`https://visa.umaxica.app`), module by module, and records the results.

Run it after a change to Discovery, PAR, the authorization endpoint, client authentication, DPoP,
token or userinfo behaviour, ID Token signing, or sign-in, and before any certification attempt.

Out of scope: production certification (needs production clients, keys and a separate decision), and
the OIDC logout plans while sign-in is unavailable (they assume `client_secret_basic` and non-PAR
requests; see findings F1-F3 in the evidence).

## Prerequisites and owners

- Governing records: `adr/oidc-rp-scope-umaxica-tlds-only.md` (decision 6, development-only
  conformance clients), `adr/oidc-claims-decision.md` (`claims` parameter),
  `plans/2026-11-20-milestone-1-standard-interface.md` (target plans),
  `plans/2026-11-25-oidf-conformance-client-key-rotation-backlog.md` (key rotation).
- Owner: a suite account (sign-in with Google or GitLab at the suite) and a test account at Visa.
- **Turnstile ownership.** Access implements and verifies Cloudflare Turnstile on sign-up and on
  email and secret sign-in (`CLOUDFLARE_TURNSTILE_VISIBLE_SITE_KEY`,
  `CLOUDFLARE_TURNSTILE_VISIBLE_SECRET_KEY`, `CLOUDFLARE_TURNSTILE_SITE_STEALTH_KEY`,
  `CLOUDFLARE_TURNSTILE_SECRET_STEALTH_KEY`). The secret values are held by Governance. Any change
  of Turnstile keys, including switching to Cloudflare's test keys, is coordinated with the
  Governance secret owner and never done by editing values ad hoc in Access.
- Agent boundaries: an agent may run modules, read results and write evidence. Signing in, signing
  up, solving Turnstile, switching Turnstile keys and pasting client private keys into the suite are
  owner steps.
- Never put secret values, private keys or tokens in this runbook, evidence or chat.

## Procedure

1. **Server and tunnel.** Start the development server from the working tree that is being tested
   (puma behind the Cloudflare tunnel) and confirm
   `https://visa.umaxica.app/.well-known/openid-configuration` returns `200` with
   `Content-Type: application/json`, `issuer` equal to `https://visa.umaxica.app`, and both `RS256`
   and `PS256` in `id_token_signing_alg_values_supported`. If `RS256` is missing, the development
   RS256 key (`JWT_VISA_APP_RS256_*`) is not configured; see `docs/runbooks/jwt-key-rotation.md`.
   After changing credentials, restart with `bin/rails restart`.
2. **Conformance clients.** Set `OIDC_CONFORMANCE_SUITE_ALIAS` (development credentials) to the
   suite plan alias, restart, and build the suite configuration (client IDs `oidf-conformance-1` and
   `oidf-conformance-2`, their private JWKS, discovery URL, userinfo URL) into a git-ignored file
   under `tmp/`. The owner pastes it into the suite's JSON configuration; the file is deleted when
   no longer needed.
3. **Test account (owner, real Turnstile).** Before any Turnstile change, the owner signs up a test
   account outside an OIDC flow, passing the normal Turnstile check, and sets up the sign-in method
   used during runs (secret or passkey). Do not sign up inside an OIDC flow: switching from sign-in
   to sign-up mid-flow only works for `base-app-ww` (finding F6).
4. **Turnstile test keys (owner, coordinated with Governance). Currently not usable.** Cloudflare's
   always-pass test secret answers siteverify with `hostname` `example.com` and no `action` or
   `cdata` (checked 2026-11-25). Access verifies all three against the request
   (`lib/jit_security_turnstile_verifier.rb`; email and telephone registration, Google registration,
   email sign-in and secret sign-in), so test keys make every protected step fail closed. Do not add
   a test-key bypass; that would be test-only production code. Until a decision changes this, the
   owner passes the real Turnstile challenge whenever a flow asks for it. The rest of this step
   applies only if that changes: switch the development Turnstile keys to Cloudflare's published
   test keys for the run only, then restart. Access reads the four keys through `Rails.app.creds`
   (`lib/jit_security_turnstile_config.rb`), so environment variables of the same names take
   precedence over credentials: the switch can be done by setting the variables in the server
   process environment, without editing credentials, and is undone by unsetting them. While they are
   active, the internet-exposed development host has no bot protection on sign-up and sign-in; keep
   the window short. Never use test keys outside development.
5. **Suite plans.** Create plans with `publish` set to `No`:
   - Config OP (`oidcc-config-certification-test-plan`), discovery URL only;
   - FAPI 2.0 Security Profile Final OP with variants `plain_fapi`, `simple`, `private_key_jwt`,
     `disabled`, `openid_connect`, `dpop`, configured from step 2;
   - RP-Initiated Logout and Back-Channel Logout OP plans only when they are in scope. An existing
     plan can be reused; "Run Test" on the plan page reruns a module.
6. **Run modules one at a time.** For each module: Run Test; when the module waits for the browser,
   open the authorization URL it shows in the same browser; if Visa shows its sign-in page, the
   owner signs in; read the result (FINDINGS first, INFO lines do not affect the result).
   - Do not stop a module that is sleeping on purpose (for example the expired `request_uri` module
     waits about 90 seconds).
   - Modules that end on a Visa error page wait for a screenshot: capture the browser page and
     upload it through the suite's image uploader. The module then finishes as `REVIEW`, which is
     not a failure.
   - Keep the hosted suite unloaded: never run modules in parallel. A pause between modules is
     optional.
7. **Record.** Append one row per module to a new evidence file
   (`evidence/YYYY-MM-DD-oidf-conformance-run-XXXX.md`): plan, module, result, log ID, notes and
   findings with the spec reference and cause.

## Verification

- Discovery modules (Config OP and FAPI 2.0) pass before any flow module is run.
- `fapi2-security-profile-final-happy-flow` reaches the Auth sign-in page; after sign-in it
  finishes.
- A manual authorization URL with a mismatched `scope` or an unknown query parameter returns `400`,
  and the same `request_uri` still works with the correct URL afterwards.

## Rollback or recovery

- Restore the original Turnstile keys with the Governance secret owner and restart as soon as the
  run ends; confirm sign-up shows a real Turnstile challenge again.
- Remove `OIDC_CONFORMANCE_SUITE_ALIAS` when no run is planned; the conformance clients disappear.
- Treat the conformance client private keys as disclosed once pasted into the suite and rotate them
  per the backlog plan.

## Current status

- 2026-11-25: all 67 target modules run once; discovery and PAR-boundary modules pass; F4 fixed and
  accepted; flow modules stop at sign-in for lack of a test account. Steps 3 and 4 not yet done.
