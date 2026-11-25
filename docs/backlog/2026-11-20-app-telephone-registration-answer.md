# App telephone registration answer handoff

Status: Owner decision required (2026-11-20). Source:
`plans/2026-11-20-app-sign-flow-gap-work-order.md`, item 2.

Telephone registration already verifies the passkey, sends the bound registration credential to
Governance over the signed API, verifies its completion result, clears the registration state and
redirects to ordinary sign-in. The proposed /sign/up/guard/telephone browser callback is currently
unavailable. The browser registration-answer verifier accepts email, Google and Apple only.
Governance answers the telephone credential operation over the signed API and does not issue the
corresponding telephone registration-answer JWT for browser delivery.

Should the existing signed result remain the completion path, or should Governance issue a
telephone-specific browser answer after passkey credential commit? The latter needs an agreed
producer and verified ceremony, method, receipt and one-time binding. Accepting telephone at the
existing browser guard without these checks cannot prove that the required passkey was registered.
