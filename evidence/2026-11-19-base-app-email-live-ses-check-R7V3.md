# Base App email sign-up live SES check

Baselines: Access `dd08964ba`, Governance `48b7f16c8`.

During an approved development-only registration window, the owner reached the historical Auth
email entry and submitted the email form. The Auth email registration create action returned 303,
and the OTP screen returned 200. Access enqueued `OtpMailDeliveryJob`, and a Solid Queue worker
picked it up. The queue database had recent worker and dispatcher heartbeats.

The configured SES region was `ap-northeast-1`. SMTP TLS connected and passed certificate and host
verification. SES rejected the actual delivery attempt at SMTP authentication with
`535 Authentication Credentials Invalid`. The owner confirmed that the known AWS credential
issue prevents sending at present.

The development Governance registration flag was restored to off and verified. The account
registration, WebAuthn enrollment, H3, token exchange, and Base session finalization remain
unverified in a live browser. No recipient, code, token, state, or credential is recorded here.
