# WebAuthn registration and assertion verification (WA-001 to WA-003)

Owner: Access Auth. Status: WA-001 and WA-003 implemented and tested for the current sign-in
verifiers (2026-11-19). WA-002 applies to credential registration and remains open.

## Audit baseline and related work

The 2026-11-18 audit examined Access hotfix at
`35de4ba77d08c9320b662469f13fd2f6aa7d776d` with an uncommitted lockfile. HEAD pinned
webauthn 3.5.0. The tested bundle loaded 3.5.1, CBOR 0.6.2.2 and COSE 1.4.0 under
Ruby 4.0.9 and Rails 8.2.0.alpha. Both Auth realms routed ceremonies to their unavailable
controllers. Visa could start a pending authorization and refresh existing sessions. The audit
observed no new login, credential overwrite or assurance elevation through those routes.

Three focused Rails runs passed (84/893, 45/706 and 36/174 tests/assertions). Separate
real-signature checks matched 16 expectations across both realms. Eight examples tested a
proposed top-origin policy on an isolated RP. Browser ceremonies, physical authenticators,
old-cookie replay, revocation during verification and cross-service commit failure remained open.
Recheck routes, callers and the loaded bundle when selecting an item. For approved behavior
changes, record a failing regression with the expected cause, the minimal fix and the passing
checks after refactoring. Keep registration attestation at `none` and preserve required UV and UP.

| Related decision | Owner or boundary |
| --- | --- |
| [WA-004 Assurance evidence](2026-11-18-webauthn-assurance-evidence.md) | Access evidence consumers |
| [WA-005 Diagnostic redaction](2026-11-18-webauthn-diagnostic-redaction.md) | Rails and monitoring |
| [WA-006 Challenge consumption](2026-11-18-webauthn-challenge-consumption.md) | Access transaction storage |
| [WA-007 Registration handoff](2026-11-18-webauthn-registration-handoff.md) | Access and Governance |
| [WA-008 Org authentication policy](2026-11-18-webauthn-org-authentication-policy.md) | Org product and security owners |

## WA-001 Require top-origin verification before ceremony activation

Both surface configurations built a gem RP with `verify_cross_origin=false` and
`allowed_top_origins=nil`. The gem still checked the exact configured origin and RP ID hash.
Its check for a cross-origin parent was disabled. CSP and Permissions Policy are separate
browser controls. [RP configuration](../../app/values/webauthn/relying_party_config.rb)

Consider setting `verify_cross_origin: true` and `allowed_top_origins: []` on each RP. In the
isolated 3.5.1 check, registration and assertion accepted ordinary responses with both fields
absent. Both rejected a cross-origin flag alone, a cross-origin flag with a foreign top origin,
and a foreign top origin alone. Exercise the application RP with explicit false as well as
absence, invalid field combinations and a valid signed control. Preserve top-level Jump
navigation and existing credential compatibility.

## WA-002 Bind the returned registration ID to the attested credential ID

Static inspection found that the gem compared the outer ID and raw ID and bounded the inner ID
at 1,023 bytes. The application returned the outer ID alongside key material derived from the
attestation. The audit found no comparison of the decoded outer and inner IDs. A future writer
could associate a key with the wrong ID. Persistence through a public route was unverified.
[Registration verifier](../../app/services/webauthn/registration_verifier.rb)

Consider requiring byte equality before returning a registration result. Cover matching,
mismatching and missing IDs, plus 1,022, 1,023 and 1,024 bytes. Rejection must leave no
credential candidate eligible for persistence. This proposal concerns new registrations.

## WA-003 Keep UV policy inputs inside the purpose registry

Every named purpose required UV. The public policy constructor also accepted a caller-supplied
value, and the resolver returned any policy instance it received. This requires an internal
Ruby caller. The audit found no request path supplying such an instance.
[UV policy](../../app/values/webauthn/uv_policy.rb)

Consider accepting purpose names and the registry's own instances only. Exercise all six
purposes, existing registered instances, an unregistered instance and an unknown purpose.
Keep the server-side UV and UP checks and real-signature positive and negative controls.

## Checks to revisit when a public sign-in path exists

The audit verified wrong-key, UV and UP refusals, single-response backup flag consistency
and the verifier's zero and increasing counter behavior. Governance owned the credential.
Reconcile the intended retention of backup flags and counters with the current handoff contract
before considering a writer or a migration. Test revocation after options issuance and during
verification, actor and returned handle binding, legitimate BS changes and, if counters are
updated, concurrent or out-of-order assertions. For descriptor privacy, compare unknown
identifiers and accounts with zero, active or revoked keys across repeated requests, including
response size, IDs, transports, errors and timing. A fixed 503 on the disabled path provided
no measurement of a live options response. [Identifier-first sign-in](../../adr/passkey-identifier-first-sign-in.md).

Protocol references: [W3C Level 3 Recommendation, sections 7.1 and 7.2](https://www.w3.org/TR/2026/REC-webauthn-3-20260825/),
[Jannett et al., Table 2](https://www.usenix.org/system/files/usenixsecurity26-jannett.pdf).
