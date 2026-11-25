# Reference OIDC probe readiness

Status: Blocked. Source: sign-flow cleanup work order, B3.

The local reference RP checkout at `cd7d2bd` is a scaffold. Running `bun run index.ts` with
installed Bun outputs `Hello via Bun!` and exits. It has no login, callback, refresh, or logout
implementation to exercise against Visa, though its working package manifest lists `openid-client`.
Its design also calls for a development-only client registration.

Owner decision needed: identify the runnable, unmodified reference checkout and its registered
development client, or authorize completing the reference RP scaffold and registering it. No Visa
workaround was applied and no interoperability result was obtained.
