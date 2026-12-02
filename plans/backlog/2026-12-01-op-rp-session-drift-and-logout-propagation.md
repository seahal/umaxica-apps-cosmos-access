# Problem Statement: OP-to-RP Session Drift and Logout Propagation

Status: out of scope for the current cycle; recorded as a design question for future multi-RP work.

## Problem Statement

Currently, the OP (`visa`) only notifies RPs of logout via event-driven Back-Channel Logout when an authority-stop transaction commits (`OpOutboxDispatchJob`). There is no periodic OP-to-RP mechanism to instruct RPs to sign out or reconcile session state.

As a result, OP and RP session states can drift in scenarios such as:

1. **Missed or single-attempt Back-Channel Logout delivery**
   - `OpOutboxDispatchJob` currently treats `base-app-ww` and `base-org-ww` as `SINGLE_ATTEMPT_CLIENTS`, so a transient failure leaves the RP signed in even after OP authority stops.
2. **OP browser session vs. DB grant divergence**
   - An RP can continue operating with an active `OpAppGrant` / refresh token even when the OP browser session appears signed out or cannot be bound during `/oidc/logout`.
3. **Scaling to multiple RPs**
   - Once multiple RPs participate in the same OP session, relying solely on one-shot push notifications without a clear reconciliation contract increases the risk of inconsistent sign-in state across RPs.

## Design Questions for Later

- Should session reconciliation rely on **RP-initiated pull** (`POST /oidc/session_status`, token refresh, or short access-token lifetimes) rather than periodic OP-initiated pushes?
- Should Back-Channel Logout retry policy be generalized beyond `SINGLE_ATTEMPT_CLIENTS` when multiple RPs are connected?
- Is a standard signal mechanism (e.g., Shared Signals / CAEP) warranted in the future, or are Back-Channel Logout + RP pull sufficient?
