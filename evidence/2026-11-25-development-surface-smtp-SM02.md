# Separate development OTP SMTP configuration

Base HEAD: `d29379d77dd7bae83888f7c098cb3bc9f725ba55`. Verified with uncommitted SMTP configuration
and Mailer changes. Unrelated working-tree changes were present.

- A development Rails runner rendered one App and one Org OTP message without sending. Each selected
  its configured From address and independently sourced password with the expected TLS and LOGIN
  settings. The passwords differed.
- The restricted Mailer test run could not connect to the local PostgreSQL socket. Retrying with
  socket access yielded 8 tests, 43 assertions, no failures or errors.
- No live email was sent in this check. Production configuration was unchanged.
