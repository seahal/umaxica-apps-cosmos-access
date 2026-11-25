# Verify Cloudflare Access at the Flipper origin

Development Flipper at `flipper-access.umaxica.dev` is behind Cloudflare Access. With Flipper's Basic authentication disabled on this hostname, requests that reach Rails directly can bypass the edge login. Flipper can read and change feature flags.

- Verify the `Cf-Access-Jwt-Assertion` at the Rails origin before forwarding requests to Flipper. Check the signature against the team's signing keys and validate the issuer, application audience, and expiration.
- Reject missing or invalid assertions before reaching Flipper, including on requests sent directly to the origin. Keep the check scoped to the Flipper hostname and preserve the authentication configured for other hosts.
- Verify that an authorized Cloudflare Access session can view and change flags and that requests with missing, invalid, expired, or wrong-audience tokens cannot.
