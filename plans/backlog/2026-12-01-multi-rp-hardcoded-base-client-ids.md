# Multi-RP Support: Remove Hardcoded `base-app-ww` / `base-org-ww` Assumptions

Status: deferred until the RP mock is ready and can be exercised with two RPs (`RP x 2`).

## Context

While investigating OP/RP session and logout behavior ahead of adding an RP mock, we found three OP-side places where client handling is hardcoded to `base-app-ww` / `base-org-ww`.

These should be investigated and generalized once the RP mock exists and we can test multi-RP flows end to end.

## Hardcoded Locations

1. **Session status endpoint (`POST /oidc/session_status`)**
   - File: `app/controllers/concerns/visa_session_status_response.rb` (`REALMS`)
   - Current behavior: Maps `"app"` to `"base-app-ww"` and `"org"` to `"base-org-ww"`, rejecting other registered RP clients.

2. **OIDC logout cancel / operation tracking**
   - File: `app/controllers/concerns/sign_oidc_logout.rb` (`oidc_logout_operation_model`)
   - Current behavior: Only enables logout operation tracking and the Cancel button when `client_id == "base-#{sign_surface_name}-ww"`.

3. **Back-Channel Logout retry policy**
   - File: `app/jobs/op_outbox_dispatch_job.rb` (`SINGLE_ATTEMPT_CLIENTS`)
   - Current behavior: Hardcodes `SINGLE_ATTEMPT_CLIENTS = %w(base-app-ww base-org-ww)` instead of deriving retry behavior from client configuration or general policy.

## Next Steps

- Revisit once the RP mock is available.
- Verify multi-RP (`RP x 2`) flows for session status, logout confirmation/cancel, and Back-Channel Logout delivery.
- Replace hardcoded client IDs with registry-backed or policy-backed resolution where appropriate.
