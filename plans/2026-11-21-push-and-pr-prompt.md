# Push and Pull Request — Codex Prompt (2026-11-21)

Use when the owner says to push. Applies to both `umaxica-apps-cosmos-access` and
`umaxica-apps-cosmos-governance`.

## Prompt

```text
Prepare and push the local hotfix branches of umaxica-apps-cosmos-access and
umaxica-apps-cosmos-governance, then open one pull request per repository into develop.
Follow each repository's AGENTS.md. Never force-push, never push to develop directly, never
rewrite published history.

Facts at the time of writing (re-check, they may have changed):
- Local branch `hotfix` tracks `origin/develop`. A bare `git push` may fail or target develop, so
  always name the remote branch: `git push origin hotfix`.
- Unpushed commits: about 245 in Access, about 142 in Governance.
- Both worktrees hold uncommitted and staged work by other sessions. A push sends commits only;
  do not commit, stage, unstage, stash or discard any of that work.

1. Review what will be pushed, per repository:
   git log --oneline origin/develop..hotfix
   Confirm every commit belongs to the owner's work. Report anything unexpected and stop.

2. Sensitive-data check on the commits to be pushed (not the worktree):
   Search the diff `git diff origin/develop...hotfix` for private keys, JWTs, refresh tokens,
   client secrets, passwords, API keys, real e-mail addresses or telephone numbers, IP addresses
   of real users and cookie values. Pay special attention to evidence/, plans/, docs/ and test
   fixtures. Report each hit with path and commit; do not push if a real secret or personal data is
   found. Test-only, clearly synthetic values are fine; list them.

3. Run the full local gate in each repository: bin/ci.
   Known pre-existing problems (do not fix them in this task): whole-repository RuboCop offenses
   (about 178 in Access, 41 in Governance), the Access revocation FQDN format mismatch, the
   historical Chronicle audit assertion, six Auth ceremony failures that predate 2026-11-20, and
   the Governance schema-drift stop on the Zenith HMAC definer role. Separate these from any new
   failure. A new failure caused by the branch blocks the push: report it and stop.

4. Push each branch:
   git push origin hotfix
   (from each repository root). Do not use --force or --force-with-lease.

5. Open one pull request per repository with gh, base develop, head hotfix:
   gh pr create -R seahal/umaxica-apps-cosmos-access --base develop --head hotfix
   gh pr create -R seahal/umaxica-apps-cosmos-governance --base develop --head hotfix
   PR body, in English:
   - Summary of the main changes: Auth screen redesign (views only); sign-out decisions (single
     confirmation at Visa, cancel stops everything); Base sign-in without session_status;
     session-limit resolution; FAPI A1/A3/A8 (Access) and G1/G3 plus refresh-token storage
     (Governance); concurrent session limits App 3 (4), Org 2 (3); ADRs, plans and backlogs.
   - Deployment notes:
     * New empty tables: Access App session-limit resolution; Governance encrypted refresh-token
       tables in rp_base_app and rp_base_org. No backfill. Run migrations before the app.
     * Order between the repositories does not matter: Access accepts client assertions with or
       without the old typ claim, and Governance treats the refresh pair as optional.
     * Base liveness still uses session_status; the switch to periodic refresh is a later change.
   - Verification: link the evidence/ files of 2026-11-20 and 2026-11-21; list the pre-existing
     failures from step 3 as known and unrelated.
   - End the PR body with:
     🤖 Generated with [Claude Code](https://claude.com/claude-code)
   Do not enable auto-merge. Do not request reviewers unless the owner names them.

6. Report: commits pushed per repository, step 2 findings, bin/ci results (new vs known), PR URLs.
```
