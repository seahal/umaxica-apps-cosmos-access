# Development SMTP relay override

Base HEAD: `d29379d77dd7bae83888f7c098cb3bc9f725ba55`. Checked the uncommitted development
environment change. Unrelated working-tree changes were present.

- `ruby -c config/environments/development.rb` and `bin/rubocop config/environments/development.rb`
  passed.
- Three `direnv exec . env … bin/rails runner -e development` boots confirmed the Cloudflare SMTP
  settings with a dummy password, the original SES selection with the override host unset, and local
  file delivery taking precedence even when an override host was set and its password was absent.
- With SMTP override active and its password unset, development boot failed with a `KeyError` naming
  `ACCESS_DEVELOPMENT_SMTP_PASSWORD`, as expected.
- Compared the effective development SMTP settings with the unchanged production configuration. Both
  use Mail SMTP with port 465, implicit TLS, LOGIN and peer verification. Production still points at
  SES.
- Live delivery was not attempted. Cloudflare credentials, sending-domain setup and a verified test
  recipient were not supplied for this check.
