[![CI](https://github.com/seahal/umaxica-apps-cosmos-access/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/seahal/umaxica-apps-cosmos-access/actions/workflows/ci.yml)
![GitHub last commit (branch)](https://img.shields.io/github/last-commit/seahal/umaxica-apps-cosmos-access/main)

# Umaxica Apps Cosmos Access

## Routing

- `auth`: the credential gateway for the App and Org authentication realms.
- `visa`: the OpenID Provider (OP), including discovery, JWKS, authorization, token, and
  browser-bound authority flows for those realms.
- `mission`, `flipper`, `blazer`, `pghero`, `swagger`, and `coverband`: development operations tools
  on their own host-constrained routes.

This Rails process draws only Auth, Visa, and those six development tools. It has no relying-party
(RP) surface; unregistered and retired hosts receive the non-disclosing JSON 404. OIDC client
registrations for RPs in other repositories remain part of Access's OP configuration.

Visa App and Org accept validated `GET` and `POST /oauth/authorize` starts, persist a pending
authorization/admission handoff, and return a `303` through Jump to the matching Auth sign-in
sentry. Auth sentries and credential ceremonies remain unavailable; authorization result,
cancellation and switching are not enabled, so this start does not authenticate a subject or issue
an authorization code.

The Governance-to-Visa server-pushed revocation receiver was removed on 2026-11-23. No browser-
carried pull replacement is implemented yet. The APP authorization-result finalizer still reads
retained Governance revocation receipts; the receipt tables and models remain in place.

## Stack

### Backend

- Ruby on Rails (`8.2.x`, pre-release)
- Podman services for local infrastructure
- Storage: PostgreSQL (with Solid Queue), Valkey/Redis

### Frontend

- Server-rendered ERB with Rails forms
- Propshaft for static assets and plain ES modules for browser APIs such as WebAuthn (no Hotwire)
- Bun and Node.js for linting, formatting, type checking, OpenAPI checks, and Playwright

### Infrastructure

- Dev: FakeCloud
- Test: N/A
- Prod: N/A
- CI: GitHub Actions
- CD: N/A

## Frontend and Assets

UI implementation follows the Digital Agency of Japan Design System introduction and
`docs/reference/digital-agency-design-system.md`, with `DESIGN.md` as the canonical specification
for Access screens. Views are server-rendered from `app/views/`. Auth loads WebAuthn and the
browser history guard as external ES modules through Propshaft. In production only these six Auth
modules are served by Rails on the Auth hosts, using fingerprinted URLs.

Useful commands:

```bash
bin/dev
bin/rails assets:precompile
bin/rails assets:clobber
```

## Local Setup

- Docker Compose, or rootless Podman with `podman-compose`
- Ruby `4.0.x`
- Bundler
- Node.js `26.13.1` and Bun `1.4.0`, provided by the Vite+ global CLI (`vp env`) from `engines.node`
  and `packageManager` in `package.json`

### Credentials and tools

mise installs Ruby from `.ruby-version`; Vite+ (`vp env`) installs Node.js and Bun from
`package.json`. The tracked `.envrc` supplies local defaults. Review and authorize it in your shell.
Provision the development and test Rails credential keys through the development lead, and put
machine-specific environment settings in the ignored `.envrc.credential` or `.envrc.local`.

```bash
mise install
vp env install
direnv allow
install -d -m 0777 tmp/sock/pg
podman compose up -d
```

Compose runs PostgreSQL, Valkey, and FakeCloud. Rails and Bun run on the host. Development PostgreSQL
uses loopback port 5432 for the primary. Rails tests connect to the primary over the worktree's
`tmp/sock/pg` socket. The Cloudflare connector uses the local token when configured.
Stop the stack with `podman compose down -t 120` so PostgreSQL can shut down cleanly.

For new database volumes, create the development and test databases and run migrations before setup.
Some migrations insert reference rows that the structure dumps omit. Use the migrations-only
procedure in [the DB workflow](docs/operations/db-workflow.md). On existing initialized volumes, run
`bin/setup --skip-server` directly.

WebAuthn uses one RP ID and one exact origin per surface (`app` and `org`). Production requires them
as environment variables; other environments read the same variables first and fall back to the
encrypted credentials `webauthn.<surface>.rp_id` / `origin`. A missing value raises. The RP ID must
equal the origin host (`app/values/webauthn/relying_party_config.rb`).

```bash
WEBAUTHN_APP_RP_ID  WEBAUTHN_APP_ORIGIN
WEBAUTHN_ORG_RP_ID  WEBAUTHN_ORG_ORIGIN
```

`bin/setup` installs Ruby gems, runs `bun install --frozen-lockfile` and `bin/rails db:prepare`,
clears logs and temp files, then starts `bin/dev` (pass `--skip-server` to stop before that).

If dependencies are already installed, you can start development directly:

```bash
bin/dev
```

`bin/dev` is the unified local entrypoint. It runs `bin/rails db:prepare` unless
`SKIP_DB_PREPARE=1`, then starts:

- `web`: Rails server on loopback port `3010`
- `jobs`: `bin/jobs start`

## Development URLs

Modern browsers resolve `*.localhost` to `127.0.0.1`, so extra `/etc/hosts` entries are usually not
needed.

Rails listens on the host port configured by `.envrc`. Compose publishes PostgreSQL, Valkey, and
FakeCloud only on loopback.

| Surface        | Development hostnames                                          |
| -------------- | -------------------------------------------------------------- |
| Auth App / Org | `auth.app.localhost`, `auth.org.localhost`                     |
| Visa App / Org | `visa.app.localhost`, `visa.org.localhost`                     |
| Mission        | `mission.core.dev.localhost`, `mission-access.umaxica.dev`     |
| Flipper        | `flipper.core.dev.localhost`, `flipper-access.umaxica.dev`     |
| Blazer         | `blazer.core.dev.localhost`, `blazer-access.umaxica.dev`       |
| PgHero         | `pghero.core.dev.localhost`, `pghero-access.umaxica.dev`       |
| Swagger        | `swagger.core.dev.localhost`, `swagger-access.umaxica.dev`     |
| Coverband      | `coverband.core.dev.localhost`, `coverband-access.umaxica.dev` |

Use the Rails port from `.envrc` with the local hostnames above. Live edge routing is managed
separately.

## Code Quality

This project organizes code quality around the ISO/IEC 25010 System / Software Product Quality
model. The `Linting and Formatting` / `Testing` / `Security and Quality Checks` sections below each
correspond to concrete, operational means of supporting these quality characteristics.

```mermaid
flowchart LR
  Q["System / Software Product Quality"]

  Q --> FS["Functional Suitability"]
  Q --> PE["Performance Efficiency"]
  Q --> C["Compatibility"]
  Q --> U["Usability"]
  Q --> R["Reliability"]
  Q --> S["Security"]
  Q --> M["Maintainability"]
  Q --> P["Portability"]

  FS --> FS1["Functional Completeness"]
  FS --> FS2["Functional Correctness"]
  FS --> FS3["Functional Appropriateness"]

  PE --> PE1["Time Behaviour"]
  PE --> PE2["Resource Utilization"]
  PE --> PE3["Capacity"]

  C --> C1["Co-existence"]
  C --> C2["Interoperability"]

  U --> U1["Appropriateness Recognizability"]
  U --> U2["Learnability"]
  U --> U3["Operability"]
  U --> U4["User Error Protection"]
  U --> U5["User Interface Aesthetics"]
  U --> U6["Accessibility"]

  R --> R1["Maturity"]
  R --> R2["Availability"]
  R --> R3["Fault Tolerance"]
  R --> R4["Recoverability"]

  S --> S1["Confidentiality"]
  S --> S2["Integrity"]
  S --> S3["Non-repudiation"]
  S --> S4["Accountability"]
  S --> S5["Authenticity"]

  M --> M1["Modularity"]
  M --> M2["Reusability"]
  M --> M3["Analysability"]
  M --> M4["Modifiability"]
  M --> M5["Testability"]

  P --> P1["Adaptability"]
  P --> P2["Installability"]
  P --> P3["Replaceability"]
```

## Linting and Formatting

```bash
bundle exec rubocop
bundle exec rubocop -a
bundle exec erb_lint .
bundle exec erb_lint -a .
bun run check
bun run fix
```

Use `rubocop -a`, `erb_lint -a .`, and `bun run fix` to apply auto-fixes where available.

## Testing

### Rails Tests

```bash
bundle exec rails test
COVERAGE=true bundle exec rails test test/
```

Rails generates a Valkey test-run namespace when one is not supplied. Coverage reports are written
to `coverage/`. Set `PARALLEL_WORKERS=1` for a focused run when diagnosing a failure.

### Rails Browser Tests

The Playwright suite drives server-rendered Rails pages in Chromium:

```bash
bun run test:e2e:rails
bun run test:e2e:rails e2e/rails/auth-public.spec.ts
```

See [Rails browser E2E](docs/operations/rails-browser-e2e.md) for setup, scope, and artifact
handling.

## Security and Quality Checks

```bash
bundle exec brakeman --no-pager
bundle exec bundler-audit check --update
bun audit
bundle exec debride
```

`debride` is configured for Rails-aware analysis and can also be scoped to specific paths:

```bash
bundle exec debride app/services
DEBRIDE_MINIMUM=5 bundle exec debride
```

## Logging

Application logging is structured. Prefer event-style logging over ad hoc `Rails.logger` calls when
adding domain events or operational signals.

```ruby
Rails.event.notify("user.created", user_id: user.id)
Rails.event.tagged("auth") { Rails.event.notify("login.success", user_id: user.id) }
```

## Pre-commit Checks

Run the Lefthook pre-commit checks before committing:

```bash
lefthook run pre-commit
```

The pre-commit hook formats staged files with oxfmt, autocorrects them with oxlint and RuboCop, and
compiles every ERB template when a view changed. The pre-push hook runs `bun run ci` (formatting,
lint, type checking, dead-code, and OpenAPI checks). Security audits and the full Rails suite run in
CI, not in the hooks.

## Troubleshooting

| Problem                                  | Fix                                                                          |
| :--------------------------------------- | :--------------------------------------------------------------------------- |
| Tests fail because databases are missing | Run `bin/rails db:prepare`                                                   |
| `bin/dev` stops during boot              | Check `PUBLIC_AUTH_*_URL` and database availability                          |
| Credentials cannot be decrypted          | Obtain the key; see `docs/operations/development-credential-provisioning.md` |

## Repository Knowledge Base

See [repository knowledge architecture](docs/reference/repository-knowledge-architecture.md) for
ownership, authority and lifecycle.

- [Specs](specs/README.md): accepted change contracts.
- [ADRs](adr/repository-knowledge-and-agent-harness.md): accepted decisions and their rationale.
- [Docs](docs/index.md): current engineering documentation and durable acceptance checklists.
- [Research](research/README.md): non-authoritative institutional memory and rejected approaches.
- [Plans](plans/README.md): unaccepted proposals and useful planning history.
- `evidence/`: actual observations against a stated revision, not expectations.
- [Manuals](manuals/README.md): user guidance; presence does not mean published.
- `test/`, `e2e/`: Minitest and Playwright respectively.

## Acknowledgement

- Secrets must stay in Rails credentials; do not commit plaintext secrets.
- WebAuthn origins are derived from `PUBLIC_AUTH_*_URL`; `TRUSTED_ORIGINS` is additive only.
- Public availability of this repository is not guaranteed permanently.
