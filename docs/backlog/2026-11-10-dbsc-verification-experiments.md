# DBSC Verification Experiments (2026-11-10)

Owner: Access. Status: request-level checks passed locally. Windows TPM and external RP browser
checks are pending. Use disposable development accounts and record the Chrome version, TPM
availability, realm, request statuses and refusal reason in `evidence/`. Keep proof, challenge,
cookie and token values out of the evidence. Run App and Org separately.
[Local verification](../../evidence/2026-11-22-visa-dbsc-handoff-T4C8.md)

Start by checking whether registration returns 201 on the target Chromium build. Visa accepts
proofs without `iat` when the signed challenge and endpoint audience match. If registration is
refused, record the error code and whether `aud` and `iat` were present, and keep the remaining
experiments pending. Do not record the proof or claim values.
[Chromium audience addition](https://chromium.googlesource.com/chromium/src/net/+/8c2ec4ee0951a1cdecb4faa7aacfda60ea6fc6df)

## Resolved: Chromium request header format

**Status: implemented on 2026-11-30** at the owner's request, after Chrome registration again
returned 422 on 2026-11-30. 422 refusals now log the fixed `error_code`. The `aud` prerequisite
below is unchanged. Earlier status: the owner deferred implementation on 2026-11-22.

- **Observed on Arch Linux Chromium 155.0.8059.84:** Visa App returned the registration offer
  on its sign-in completion redirect. Development access logs showed a registration POST
  returning HTTP 422 after a sign-in completion response. DevTools did not show the registration
  event on the user's PC. The logs establish that a POST reached Visa, and leave its specific
  refusal reason unverified.
- **Reproduced mismatch:** Chromium 155 sends the compact JWT unquoted in
  `Secure-Session-Response`. Its renewal request also sends an unquoted identifier in
  `Sec-Secure-Session-Id`. Visa currently expects a quoted Structured Field String for both.
  With the same disposable signed JWT, Visa's parser and verifier returned `missing_proof`
  for the unquoted form and verified the signature for the quoted form. A Linux Chromium 158
  loopback test observed the unquoted proof on the wire. The Linux tests used software keys.
  [Chromium 155 sender](https://chromium.googlesource.com/chromium/src/+/refs/tags/155.0.8059.84/net/device_bound_sessions/registration_fetcher.cc)
  [Visa parser](../../app/values/dbsc_header_parser.rb)
- **Separate prerequisite:** Chromium 155 disables `aud` emission by default. Enable the browser's
  Audience flag for the functional test. Visa requires the exact endpoint audience. The already
  implemented `iat` omission support does not address either wire-format mismatch.
  [Chromium 155 audience default](https://chromium.googlesource.com/chromium/src/+/refs/tags/155.0.8059.84/net/base/features.cc)
  [Optional issued-at verification](../../evidence/2026-11-22-visa-dbsc-optional-issued-at-I4T2.md)

**Proposed scope for owner approval:** On the Visa App and Org DBSC endpoint, accept an unquoted
compact JWT in `Secure-Session-Response` and an unquoted Visa-format identifier in
`Sec-Secure-Session-Id`, alongside the existing quoted forms. Keep the exact audience check,
signature verification, challenge expiry and single-use consumption, and same-origin checks.
Verify registration (201), renewal (204), and rejection of malformed, wrong-audience, expired,
replayed, wrong-signature, and cross-site requests on both realms using isolated local data.
Repeat the Chromium 155 software-key check. Windows TPM and the external RP flow remain separate
manual checks. This item authorizes no shared database changes.

## Accepted risks (owner, 2026-11-10)

A DBSC-bound session stops working when the device key is lost: browser data cleared, profile or
device reset, TPM cleared, or a move to another device. The user then signs in again and a new key
is registered. This is intended; a session must not survive without its key.

## Experiment 1: stolen cookies without the key (owner, manual)

Development environment and test accounts only.

1. In Chrome with DBSC and a TPM, sign in and confirm registration succeeded (developer tools show
   the registration request succeeding).
2. Copy the site's access-token and refresh-token cookies into another browser, profile or client.
3. After the bound cookie expires, submit the ordinary Visa token refresh through the existing
   CSRF-protected flow with the test refresh cookie. A CSRF refusal does not exercise DBSC enforcement.
4. Expected: refresh refused for lack of the current bound cookie; the session is revoked, so the original
   Chrome must also sign in again; no new access token is issued (check logs and records).
5. Delete the copied cookies afterwards.

## Experiment 1b: OP refresh during single sign-on to a new RP (owner, manual)

The OP session is the entry to every RP, so its DBSC binding matters most here.

1. Sign in once through Visa so the OP session is DBSC-bound (Visa's key).
2. Let Visa's short-lived bound cookie expire (or remove it), keeping the OP session alive on the
   server.
3. Open an RP that has no session yet (for example `edit.umaxica.org`), so the browser navigates to
   Visa's `/oauth/authorize` (a top-level navigation through Jump).
4. Expected: the browser pauses that navigation and calls Visa's refresh endpoint with a proof
   signed by Visa's key; Visa verifies it with its own stored key; the authorization continues
   without a new sign-in. RP-local DBSC registration is a separate future check.
5. Repeat with copied Visa cookies in another browser (no key). Record whether Visa issues an
   authorization code, whether the navigation requires sign-in, and whether ordinary token refresh
   was invoked. The caller for ordinary token refresh is still U-2.
6. Confirm the OP never receives or stores any RP's DBSC public key: each site verifies only its own
   key.

## Experiment 2: key stolen with the profile (owner, manual, optional)

Chrome's manual-testing software-key flag keeps the DBSC key in the profile instead of the TPM.
Copying that profile to another Windows machine simulates theft of the key itself. Expected: refresh
succeeds, which confirms DBSC relies on the device protecting the key. Use a throwaway profile and
remove the flag afterwards; never use it in an everyday profile.

## Experiment 3: refresh endpoint refuses forged proofs (Codex, automated tests)

The App and Org request tests exercise wrong keys and session identifiers, supplied JWKs,
expired and reused challenges, and successful renewal with the stored key. Refused renewals
preserve refresh-token state. Ordinary token refresh refuses and revokes a bound root when
the current bound cookie is missing, stale or invalid.
[Request-level evidence](../../evidence/2026-11-22-visa-dbsc-handoff-T4C8.md)

When RPs adopt DBSC, repeat Experiment 3 in each RP repository.

## Historical Windows attempt before the Visa completion changes (2026-11-22)

A Windows sign-in on 2026-11-22 left the Visa root unbound: Visa no longer offers registration at
sign-in, nothing calls the browser refresh endpoint, and the DBSC endpoint refuses browser requests
without a CSRF token. The bound cookie was also found to be forgeable. The experiments wait for
[`specs/visa-dbsc-completion/spec.md`](../../specs/visa-dbsc-completion/spec.md).

Linux: Chrome ships DBSC with TPM keys on Windows (Chrome 146) and announces macOS next; Linux has no
TPM support. The `enable-bound-session-credentials-software-keys-for-manual-testing` flag uses
software keys (ES256 only) and removes DBSC's security guarantees, so it is usable for functional
checks only, not for experiments 1 and 2.
