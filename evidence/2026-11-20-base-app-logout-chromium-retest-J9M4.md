# Base App Chromium logout completion

The owner operated Chromium against the development tunnel. Access HEAD was
`1aac8a5d808f7bdd34c4290f90224dc486615051` and Governance HEAD was
`213b476184b14e4a40cfe2ed76ef8209d7f6fa76`. Both worktrees contained other changes. The Governance
build included the intermediate Jump response cookie fix in `45201e1d6`.

The App browser reached the authenticated Base dashboard with `200`. Base `POST /sign/out` returned
`303`, and the Visa App confirmation screen loaded with `200` on the first Jump traversal. The Visa
confirmation POST returned `303`. Access recorded one acknowledged back-channel delivery, and Base
`POST /oidc/closures` returned `200`. The Base completion returned `200`, which the owner confirmed.

No Prosopite N+1 exception appeared in the observed sequence. Response cookie headers and
post-completion protected navigation were not captured in this owner-operated run. The
browser-specific first-hop refusal remains deferred.
