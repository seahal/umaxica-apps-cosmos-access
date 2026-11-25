# App Secret browser verification

Access `eda79a9a2`, Governance `264e85520`. Both development
worktrees contained unrelated changes. Governance was restarted with
its local-only Secret reissue cutoff and without database preparation.
The operator used a synthetic account and a confirmed single-use
Secret issued after that cutoff. The operator completed Turnstile in
the browser. No feature flag, credentials file, or AWS configuration
was changed.

The final Auth Secret submission returned 303, followed by 303 from
the Auth handoff and Visa result. Visa token exchange first returned
400 and then 200. Base's OIDC callback returned 303, and the dashboard
returned 200 after its initial 302. An earlier Secret submission
returned 422. The specific reason for that earlier refusal was not
established. This run did not exercise logout.
