# Cloudflare SMTP for Access development

Status: Backlog follow-up recorded on 2026-11-25.

Use Cloudflare Email Sending over SMTP for real email delivery in the Rails development environment.
Keep automated tests on Action Mailer `:test` with no external delivery, and keep production on
Amazon SES SMTP.

Access has a local development setup with separate App and Org sender addresses and SMTP
credentials. Document how to reproduce that setup on another workstation and verify both OTP flows
against Cloudflare-verified test recipients. Store credentials in local ignored credential files,
never in the repository. Cloudflare Free is for verified test recipients, not for arbitrary public
recipients.
