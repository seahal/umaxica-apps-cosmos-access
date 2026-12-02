# Auth App toggle refusal taxonomy check

HEAD: `74fb23889174d30fb4ee2c61249a5975f142b777`.

Checked the uncommitted refusal-code additions in
`app/values/identity_step_up_ceremony_contract.rb` in a workspace containing unrelated edits.
The three-layer flow implementation was not present.

- Standalone `bundle exec ruby` with the JWK and contract files loaded accepted each of
  the four toggle refusal codes through the contract error initializer.
- `bin/rubocop app/values/identity_step_up_ceremony_contract.rb` passed.
- `bundle exec erb_lint --lint-all` passed across 1028 templates.
- Full `bin/rubocop` reported 16 offenses outside the modified contract.
- `bin/rails test` stopped during boot because `PUBLIC_AUTH_SERVICE_URL` was missing.
  No HTTP behavior is established by this check.
- `git diff --check` passed.
