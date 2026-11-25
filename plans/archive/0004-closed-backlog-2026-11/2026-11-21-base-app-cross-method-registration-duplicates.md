# Base App registration identifiers

Archive note: closed and archived on 2026-11-23 (closed by owner clarification; proposal withdrawn).

Status: Closed by owner clarification. Google and Apple credentials use the provider issuer and
subject. The site verifies and manages email addresses separately.

Google requests only `openid`. Apple requests neither email nor name. Social registration records
the provider identity without creating a site email binding. A repeated registration with the same
active provider issuer and subject is refused. PostgreSQL enforces uniqueness for the unreleased
binding.

Site email registration checks effective site email bindings for the normalized address. An address
held by a provider and never registered on this site does not reserve that address here. Separate
accounts can exist for the same person, while a site email address remains unique among effective
site bindings. Birthdate eligibility is evaluated separately.

The owner confirmed the existing policy. The proposal to collect provider email for cross-method
duplicate detection is withdrawn.
