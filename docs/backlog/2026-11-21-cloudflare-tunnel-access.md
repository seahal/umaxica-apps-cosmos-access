# Cloudflare Access in front of the Cloudflare Tunnel

Status: Pending (owner, 2026-11-22). Security risk remains high. Full protection is deferred because
the current system design does not work behind Access; see the 2026-11-22 attempt below.

## 2026-11-21 owner instruction

Security risk: high. Do this first. Until it is done, anyone on the internet who learns a tunnel hostname can reach the development application, including its sign-in and admin surfaces.

The owner instructed on 2026-11-21 that every hostname this application exposes through Cloudflare Tunnel must sit behind Cloudflare Access. Today the tunnel publishes the development application to the internet with no access control at the edge.

Done when:

- Each tunnel public hostname has a Cloudflare Access application with an allow policy limited to the owner, such as a specific email identity or a service token for automation.
- Requests without a valid Access session are refused at the Cloudflare edge before they reach the tunnel.
- Endpoints that external parties must call, such as OIDC callbacks and provider webhooks, are listed. Any bypass policy is scoped to exact paths and justified in this entry.
- Tunnel credentials stay in `.envrc.credential` only, following the existing direnv credential policy.

## 2026-11-22 attempt

Observations from unauthenticated `curl` requests outside Access:

- Before the change, `auth.umaxica.app` and `visa.umaxica.app` (`/health`, `/sign/in`,
  `/.well-known/openid-configuration`) were answered by Rails.
- With Access on every host, all Auth, Visa (app and org) and `*-access.umaxica.dev` operator hosts
  redirected to the Cloudflare Access login, and sign-in from `https://www.umaxica.app/sign?ri=jp`
  stopped.
- Cause: Base (Governance) fetches Visa discovery server to server from the public issuer
  `https://visa.umaxica.app` (`OidcOpDiscoveryClient`), then calls the PAR, token and JWKS endpoints
  it advertises. Access answered with a login redirect, and Governance logged
  `oidc.base_fapi.visa_unavailable` (`Oidc::AcmeServiceOrigin::ConfigurationUnavailable`). The
  `PRIVATE_VISA_*` settings are not used on this path.
- The owner then applied a bypass. Afterwards sign-in and sign-out worked (PAR 201, token 200,
  back-channel logout acknowledged), but the bypass covers whole hosts: `auth.umaxica.app/sign/in`,
  `visa.umaxica.app/oauth/authorize`, `visa.umaxica.org/oauth/authorize` and the Auth and Visa
  `/health` paths are answered by Rails again. `www.umaxica.app` is also answered by Rails. The
  `*-access.umaxica.dev` operator hosts still require Access.

Current state: Auth and Visa are exposed as before the 2026-11-21 instruction. Operator hosts are
protected.

## Remaining work

- Restrict the bypass to machine-to-machine endpoints only, on `visa.umaxica.app` and
  `visa.umaxica.org`: `/.well-known/openid-configuration`, `/.well-known/oauth-authorization-server`,
  `/.well-known/jwks.json`, `/oauth/par`, `/oauth/token`, `/oauth/revoke`, `/oauth/introspect` and
  `/oauth/userinfo`. These rely on application-level client authentication (`private_key_jwt`,
  DPoP, PKCE).
- Keep browser surfaces (Auth, `/oauth/authorize`, `www`) behind Access, and group the hosts into one
  Access application if separate per-host logins break cross-host redirects.
- Identify the system constraint that made path-scoped bypass fail before retrying, and record it
  here.
- Until then, stop the connector when it is not needed
  (`podman stop cosmos-access_cloudflare-tunnel_1`) to shorten exposure.
