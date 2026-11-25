# Permissive CSP `style-src` / `style-src-elem` (`:https`) and broad `img-src` / `font-src`

Status: open (Medium finding from 2026-11-22 security audit).
Baseline: `eda79a9a2e3899f47aab3b547fb4e4d00a38e496` plus working tree.

## Affected location

- `config/initializers/content_security_policy.rb:55`, `72`, `89`, `96`, `106`

## Observation

The Content Security Policy configures:

- `policy.style_src(:self, :https)` (line 89)
- `policy.style_src_elem(:self, :https)` (line 96)
- `policy.font_src(:self, :https, :data)` (line 55)
- `policy.img_src(:self, :https, :data)` (line 72)

## Risk

Allowing bare `:https` in `style-src` and `style-src-elem` permits loading stylesheets from any
HTTPS origin on the internet, weakening nonce-based style enforcement
(`content_security_policy_nonce_directives`, line 106). Combined with `:https` in `img-src` and
`font-src`, any CSS injection provides an exfiltration channel for DOM attributes (such as CSRF
tokens or form inputs) to attacker-controlled HTTPS origins.

## Recommended remediation

Remove bare `:https` from `style_src` and `style_src_elem` (restricting to `:self`, the configured
asset host if needed, and nonces), and narrow `img_src` / `font_src` to `:self` plus explicitly
required origins.
