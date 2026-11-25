# Base App email signup Governance verification

Governance change: `0e9fecf4e`, tested in the local working tree before commit. Access design:
`55eccdd22`.

```sh
direnv exec . bin/rails test test/operations/client_registration_{account_creator,start_committer}_test.rb test/jobs/client_registration_{expiry,purge}_job_test.rb
```

Four runs, 28 assertions, zero failures, errors or skips. The tests cover pending email registration
without premature account creation, refusal before writes if the signed passkey record is missing,
expiry and purge. Signature validation belongs to the H3 receiver. The browser H3 receiver, Auth
signup handoff, H3 retry/cancel races, and end-to-end browser session issuance are not verified by
this run.
