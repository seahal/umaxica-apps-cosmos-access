# Development ingress, diagnostics and asset publication

Deferred for owner review. The [audit index](2026-11-18-security-review.md) identifies
the revision, uncommitted configuration and verification scope.

## Local ingress observed on November 18

| Service | Observed host binding |
| --- | --- |
| Rails and Vite | `127.0.0.1` on 3010 and 3016 |
| PostgreSQL writer and replica | `127.0.0.1` on 5432 and 5433 |
| Valkey instances | `127.0.0.1` on 6379, 6380 and 6381 |
| FakeCloud | `127.0.0.1` on 4566 |

The Access Cloudflare Tunnel container was running. The working Compose file starts the
connector by default and maps the host loopback for ingress. Its metrics listener is on
container loopback, and the file publishes no SSH port. The README still described a required
`tunnel` profile. A loopback socket limits direct connections on the host, while a connector
with a valid configuration can reach that same socket. The review did not inspect the account's
ingress rules, origin firewall, Cloudflare Access policies or public reachability.
[Compose](../../compose.yaml#L313), [README](../../README.md),
[development port inventory](../operations/development-host-port-exposure.md) and
[private origin policy](../operations/cloudflare-private-origin.md).

Development uses `consider_all_requests_local = true` for allowed hosts, including tunnel
traffic. A caller admitted by the edge can receive detailed errors, framework route and
environment information, and implementation paths. The historical decision accepted detailed
errors for remote development. Mission, Flipper, Blazer, PgHero, Swagger and Coverband have
separate host constraints and server-side Basic authentication. The audit observed Basic
authentication preceding both Swagger middleware handlers. These checks protect the staff tools.
The framework's development diagnostics have a separate admission boundary.
[Development configuration](../../config/environments/development.rb#L17),
[route mounts](../../config/routes.rb) and [earlier tunnel decision](../../evidence/2026-10-07-dev-detailed-errors-reenabled-for-tunnel-W5N3.md).

Health, readiness and the machine-readable operational endpoints can be reached at the origin.
Readiness issues database queries. The intended public isolation is an edge rule administered
outside this repository. The tunnel's private metrics listener and the Rails health routes have
different exposure paths. [Health edge contract](../../adr/internal-health-endpoint-edge-isolation.md)
and [readiness implementation](../../app/services/health.rb).

**Decision for development.** Decide whether the default connector and detailed errors still
fit the audience that can reach the development hostnames. If the exposure remains accepted,
reconcile the startup documentation and record which edge policy covers each host and its
diagnostics. Separate origin, edge and local-listener evidence at the next review.

## Production and staging configuration

The audited revision refuses to boot Rails in production pending database configuration. Its
production settings assume TLS termination at a trusted proxy, enforce HTTPS, configure one
year of HSTS with subdomains, disable detailed errors and disable Rails static file service.
The production session cookie uses a host-only `__Host-` name, Secure, HttpOnly and
SameSite=Lax. CSP runs in enforcement mode with nonces for scripts and styles. The CORS
initializer contains a commented example and supplies no wildcard policy. CDN-added headers,
actual cookies, TLS termination and origin exposure in staging or production remain unverified.
[Boot guard](../../config/application.rb), [production settings](../../config/environments/production.rb),
[session cookie](../../lib/jit_session_cookie_config.rb),
[CSP](../../config/initializers/content_security_policy.rb) and [CORS](../../config/initializers/cors.rb).

The S3 Terraform module blocks public ACLs and public policies. Development and staging-development
configuration describe buckets, but their effective policies and retained objects were outside the
audit. The container build excludes the repository's `.git` directory, environment files such as
`.env`, and Rails credential key files. Vite's hidden source maps still exist as files, and
the production image copies the complete built asset directory. A publisher that copies those maps
to a publicly readable asset host could expose original frontend source. Actual asset-host
contents and direct public access to source maps were unverified.
[Bucket module](../../terraform/modules/object_storage/main.tf),
[staging-development configuration](../../terraform/environments/staging-development/main.tf),
[Docker exclusions](../../.dockerignore), [Podman exclusions](../../.containerignore),
[Vite configuration](../../vite.config.ts#L34) and [asset copy](../../Containerfile).

**Decision before publishing.** Decide which artifacts may leave the image for the public asset
host and where any private source maps belong. A release review could compare the published
manifest and object inventory against that decision, then check effective response headers,
origin access and storage policy in the intended environment.
