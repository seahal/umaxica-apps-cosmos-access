# CloudFront static homepage for Access

Status: Backlog item recorded on 2026-11-27. Not yet implemented (pending Rails deployment).

## Goal

Serve the Access homepage statically via AWS CloudFront instead of Rails controllers in order to
minimize the Rails application's attack surface.

## Scope and constraints

- Cover the homepage only. Do not perform dynamic switching based on authentication state, sessions,
  or authorization at the CDN layer.
- Use standard AWS CloudFront features:
  - Private S3 origin with Origin Access Control (OAC) and public access blocked.
  - Explicit Response Headers Policy for security headers (`Strict-Transport-Security`,
    `X-Content-Type-Options: nosniff`, `Content-Security-Policy`, `Referrer-Policy`).
  - CloudFront Functions only if lightweight static path routing or maintenance switching is needed.
- Keep the CloudFront distribution and origin configuration isolated from other surfaces (`cockpit`,
  `press`/`edit`, `sphere`) to preserve per-surface trust boundaries.
- After deployment, remove any redundant homepage controller/route from Rails if present.
