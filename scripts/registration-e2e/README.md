# Local registration OIDC browser check

Run with a sibling Cosmos Cockpit checkout. Both checkouts need their normal
local configuration, dependencies and test datastores. Prepare the Rails test
databases with the repository setup steps, including `RAILS_ENV=test bin/rails
db:seed` in Cockpit for the registration reference data. Access needs its
installed Playwright Chromium and built browser assets.

```bash
bash scripts/registration-e2e/run.sh ../umaxica-apps-cosmos-cockpit
bash scripts/registration-e2e/run.sh ../umaxica-apps-cosmos-cockpit email ../umaxica-apps-edge-jump
```

Telephone uses the three Rails origins and a Chromium virtual authenticator.
Email additionally bundles the actual Jump implementation from the sibling
checkout, which needs its installed Node dependencies. Jump uses a per-process
signing key and retrieves real issuer JWKS only through the loopback gateway.
The listener ports are 3290–3293, plus 3294 for Email. TLS is scoped to the run.
The normal browser test configuration is unchanged.

Email uses the ordinary development-only H1 key loader. Provision the matching
local RSA recipient pair of at least 3072 bits at these ignored developer paths
before running. Never place production keys there.

- Access public key: `config/credentials/development-base-app-h1-decryption-public.key`.
- Cockpit private key: `config/credentials/development-base-app-h1-decryption.key`.

The runner verifies that the pair matches before booting. The Email launcher
uses Rails development for the key guard, maps the database configurations to
verified test targets before initialization, and checks the effective
connections again before accepting traffic. Existing keys are not overwritten.
Email and SMS delivery remain test-only, and Turnstile uses a local fixture.
Governance, Jump, Auth and Visa use the real application implementations.

The runner stops its listeners and removes its temporary TLS private key on
exit. It leaves private diagnostic logs and synthetic test database records.
Keep diagnostic logs local. The browser summary contains request paths,
statuses and the verified issuance epoch, not the signed answer or cookies.

To cancel registration at the OTP screen instead of completing it:

```bash
bash scripts/registration-e2e/run.sh ../umaxica-apps-cosmos-cockpit email ../umaxica-apps-edge-jump cancel
bash scripts/registration-e2e/run.sh ../umaxica-apps-cosmos-cockpit telephone cancel
```

This scenario uses the real confirmation UI and checks Visa's cancellation
redirect to the RP with `access_denied`, Auth locator deletion, terminal
authorization and ceremony records, and HTTP 410 for both browser Back and
direct navigation with the original phase binding. It does not log the
phase binding or the cancellation handoff.
