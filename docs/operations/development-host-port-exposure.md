# Development Host Port Exposure

Rails runs on the host through mise and direnv. Podman Compose supplies PostgreSQL, Valkey and
FakeCloud. The default bindings are IPv4 loopback:

| Service            | Host ports       |
| ------------------ | ---------------- |
| Rails              | 3010             |
| PostgreSQL primary | 5432             |
| Valkey             | 6379, 6380, 6381 |
| FakeCloud          | 4566             |

Specify the loopback address explicitly for every published port. A bare `HOST_PORT:CONTAINER_PORT`
mapping exposes the service on all host interfaces. Compose services use service DNS and container
ports to reach one another. Rails tests use the primary's worktree-local socket in `tmp/sock/pg`.

The `cloudflare-tunnel` service starts with the rest of the stack on a plain `podman compose up -d`.
It uses pasta's mapped host loopback to reach Rails and publishes no host ports. Supply
`CLOUDFLARED_TOKEN` through the ignored `.envrc.credential` file; without it the connector exits
after three restarts and the rest of the stack is unaffected.

Check runtime bindings with `podman compose ps`. The tracked Compose configuration is checked by
`test/tooling/compose_host_port_exposure_test.rb`.
