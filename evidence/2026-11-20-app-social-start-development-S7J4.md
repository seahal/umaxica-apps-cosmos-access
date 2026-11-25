# Base App social OAuth starts in development

Access HEAD: a2017d833edd0a2dc809883238f55445de568e68. The running development services were used
with their current worktrees and the App sign-in, sign-up, Google and Apple availability flags
enabled.

An HTTPS client followed the regular Base sign entry, Visa authorization and Auth admission for each
independent cookie jar. It posted the rendered forms with their CSRF tokens. The check stopped at
the external redirect without contacting the providers.

| Auth POST                   | HTTP | Destination host    |
| --------------------------- | ---- | ------------------- |
| /social/google/registration | 303  | accounts.google.com |
| /social/apple/registration  | 303  | appleid.apple.com   |
| /social/google/session      | 303  | accounts.google.com |
| /social/apple/session       | 303  | appleid.apple.com   |

The command was `python3 /tmp/cosmos-social-probe.py`. This verifies the start redirects. Provider
authentication, callback, account creation and the final Base session were outside this probe.
Browser enforcement of navigation policy was also outside this HTTP-client check.
