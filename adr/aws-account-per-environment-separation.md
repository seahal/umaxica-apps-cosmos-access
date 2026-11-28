# Separate AWS Accounts for Production, Staging and Development (2026-11-19)

## Status

Accepted (2026-11-19, owner). Not implemented. The same record is kept in each of the four Cosmos
repositories (Access, Governance, Press and Sphere); only the "This repository" section differs.

Amended in Access only (2026-11-18, owner): the organization structure below (decision 8 and
"Organization Structure") is recorded here first. The other three repositories still list the
structure as not decided until they adopt this amendment.

## Context

The Cosmos applications use AWS for outbound email (Amazon SES over SMTP), SMS (Amazon SNS), object
storage (Amazon S3) and, per `adr/cosmos-jwt-ps256-and-op-signing-in-aws-kms.md`, signing keys (AWS
KMS). Every environment reads the same credential names, such as `AWS_SES_SMTP_USERNAME` and
`AWS_SES_SMTP_PASSWORD`, so the code does not show which AWS account an environment reaches.

Several properties that matter for these services are scoped to an AWS account:

- SES sending reputation (bounce and complaint rates) is measured per account and Region. Test
  traffic from development or staging can lead AWS to pause sending for the whole account, which
  would stop production OTP delivery and therefore sign-in.
- SES and SMS sandbox status, sending quotas and SMS spend limits are set per account.
- IAM credentials and KMS keys are authorized within an account. Development credentials live on
  developer machines and in local configuration; if they belong to the production account, a leak
  lets anyone send mail or SMS as production, or use production keys and data.
- This system responds to a key or credential leak by stopping the affected service, not by
  continuing to operate. Stopping only the affected environment requires the environments to be
  separate.

On 2026-11-19 Access development email delivery failed with SES SMTP authentication error
`535 Authentication Credentials Invalid`. Reissuing those credentials is the first point at which
this decision can be applied.

## Decision

1. Production, staging and development each use their own AWS account. No environment runs
   workloads, stores data or holds keys in another environment's account.
2. Credentials, IAM roles, KMS keys, S3 buckets, SES identities and SNS resources are issued per
   environment account. A credential issued for one environment must not be configured in another.
   Production credentials are never placed on developer machines.
3. The development and staging accounts keep SES and SMS in their sandbox, so they can send only to
   verified recipients. Only the production account requests SES production access and SMS
   production use.
4. Each account sets its own SMS spend limit and SES sending limits, sized for that environment.
5. Local development does not need AWS for ordinary work. It may use an emulator
   (`adr/aws-emulator-podman-staging-environment.md` in Access) or Rails file delivery for mail. The
   development account is used when real delivery or a real AWS API must be exercised.
6. A credential or key leak is handled by disabling the affected environment account's credentials
   and keys. The other environments keep operating.
7. Development email is sent from `dev.umaxica.app` (App) and `dev.umaxica.org` (Org), verified as
   SES domain identities in the development account only. The application reads each sender address
   from an environment variable with no code default; production keeps its `umaxica.app` and
   `umaxica.org` senders. The DKIM records belong in the `umaxica.app` and `umaxica.org` Cloudflare
   zones as DNS-only (unproxied) CNAMEs.

8. AWS Organizations manages the accounts as described in "Organization Structure". The management
   account runs no workloads, and people reach every account through IAM Identity Center rather than
   root or long-lived IAM user credentials.

## Organization Structure

The previous organization was inventoried on 2026-11-18. It had no organizational units, ran
production SES in the management account, and could not be operated after its only Identity Center
user lost sign-in; the owner closed it. The replacement follows this structure:

```text
Root
├── management account   (billing, Organizations, IAM Identity Center only)
├── OU: Workloads
│   ├── OU: Prod  → production account(s)
│   ├── OU: Stg   → staging account(s)
│   └── OU: Dev   → development account(s)
└── OU: Infrastructure   (added when needed: OpenTofu state, log aggregation)
```

- Start with one account per environment OU. Nested OUs (AWS allows five levels under Root) are
  added inside an environment OU only when a concrete need appears, for example separating mail from
  application workloads under `Prod`.
- Service control policies attach at OU level. A policy on `Prod` applies to every OU and account
  below it; lower levels can restrict further but cannot relax it.
- Bootstrap order: create the management account with root MFA, enable IAM Identity Center, create
  the owner's user and confirm a working access-portal sign-in including MFA registration, then
  create the OUs and environment accounts. Enable centralized root access management only after that
  sign-in is confirmed, because it removes member-account root recovery.
- Each account uses a distinct email address that the owner can receive. With plus addressing, the
  tag follows the mailbox name (`mailbox+prod@example.com`), never precedes it.

## Not Decided Here

- Whether the four repositories share one account per environment or each repository also has its
  own account per environment.
- The staging sending domain. A separate subdomain would keep its DKIM and reputation apart from
  production; avoid names that resemble other owned domains, as decision 7 does for development.
- Account IDs, Regions per environment, and the migration order.
- AWS-less Sphere Regions, which remain open in `adr/cosmos-jwt-ps256-and-op-signing-in-aws-kms.md`.

## Consequences

- Before implementation, inventory which account each environment's SES, SNS, S3 and KMS resources
  and credentials belong to, recording account aliases only, never secrets.
- If production and any other environment share an account today, move the non-production
  environment to its own account and then rotate the credentials it held.
- Each non-production account must verify its own sender identities and test recipients. Production
  access requests and limit increases are per account and take AWS review time.
- Credential configuration stays per environment; the existing variable names are unchanged.

## This repository

Access (Auth and Visa) uses SES SMTP for email OTP delivery, SNS for SMS delivery
(`app/services/outbound_sms_providers_aws_sns.rb`) and, per the PS256 record, KMS for OP signing
keys. Email OTP delivery is part of sign-up and sign-in, so a production SES suspension blocks those
flows.

## Access SES OTP senders

Owner decision (2026-11-19). Set these variables before Access boots.

| Variable                    | Development                              | Production deployment                   |
| --------------------------- | ---------------------------------------- | --------------------------------------- |
| `SMTP_FROM_ADDRESS_APP_OTP` | `otp@dev.umaxica.app`                    | `otp@umaxica.app`                       |
| `SMTP_FROM_ADDRESS_ORG_OTP` | `otp@dev.umaxica.org`                    | `otp@umaxica.org`                       |
| `AWS_SES_REGION`            | Region of the development SES identities | Region of the production SES identities |

Verify only the development sender subdomains (`dev.umaxica.app` and `dev.umaxica.org`) in the
development SES account. Tests use example addresses. For local file delivery, set
`ACCESS_DEVELOPMENT_EMAIL_FILE_DELIVERY=1` in `.envrc.local`; otherwise development uses SMTP.

To try separate OTP SMTP relays in development, set `ACCESS_DEVELOPMENT_EMAIL_SURFACE_SMTP=1` and
configure `ACCESS_DEVELOPMENT_APP_SMTP_HOST`, `ACCESS_DEVELOPMENT_APP_SMTP_USERNAME`,
`ACCESS_DEVELOPMENT_ORG_SMTP_HOST` and `ACCESS_DEVELOPMENT_ORG_SMTP_USERNAME` in `.envrc.local`.
Store `ACCESS_DEVELOPMENT_APP_SMTP_PASSWORD` and `ACCESS_DEVELOPMENT_ORG_SMTP_PASSWORD` in the
ignored `.envrc.credential`. Both relays must support implicit TLS on port 465 and SMTP LOGIN.
Configure each OTP sender address for its relay. Unset the experiment flag to use development SES
again. File delivery still takes precedence, and production uses its existing SES configuration.
