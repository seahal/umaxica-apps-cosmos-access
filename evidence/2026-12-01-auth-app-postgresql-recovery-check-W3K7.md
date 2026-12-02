# Auth App PostgreSQL recovery check

HEAD: `74fb23889174d30fb4ee2c61249a5975f142b777`.

The configured test socket directory was empty. `podman ps -a` showed
`cosmos-access-devcontainer-primary` exited with status 1. Filtered
`podman logs --tail 45` showed repeated PostgreSQL startup panics because
no valid checkpoint record could be located after interruption. This
explains the socket refusal without a Rails or migration change. No
database files, volumes, or recovery settings were changed. The test
contract fixes the configured test store, so no alternative was used.
