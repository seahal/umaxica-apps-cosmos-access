import { execFileSync } from "node:child_process";
import { randomInt } from "node:crypto";

import { expect, test } from "./auth-flow-fixtures";
import { railsOrigin } from "./settings";

test("telephone signup registers a virtual passkey through the native PATCH form", async ({
  context,
  page,
}) => {
  const fixture = execFileSync("bundle", ["exec", "bin/rails", "runner", "-"], {
    encoding: "utf8",
    input: `
client = OidcClientRegistry.find!("base-app-ww")
transaction = OidcAuthorizationTransactionCoordinator.issue!(
  surface: "app", intent: "authentication", params: {
    client_id: client.client_id, redirect_uri: client.redirect_uris_by_realm.fetch("client").first,
    response_type: "code", scope: "openid", state: SecureRandom.urlsafe_base64(32),
    nonce: SecureRandom.urlsafe_base64(32), code_challenge: SecureRandom.urlsafe_base64(32),
    code_challenge_method: "S256",
  },
).transaction
ClientOidcParContext.create!(
  transaction_id: transaction.id, issuer: OidcIssuer.for_resource_type("client"), realm: "app",
  dpop_jkt: SecureRandom.urlsafe_base64(32), prompt: "omitted", max_age: -1,
  browser_digest: SecureRandom.random_bytes(32),
)
issuance = BaseAuthAdmissionCoordinator.issue_handoff!(
  transaction:, base_browser_nonce: SecureRandom.urlsafe_base64(32), base_token: nil,
  entry_intent: "sign_up",
)
binding = ClientAuthAdmissionBinding.find_by!(entry_ref: issuance.reference)
attached, sid = ClientAuthCeremonySession.issue!(expires_at: binding.curfew_at)
binding.attach_auth_session!(auth_session: attached, confirmation_ref: SecureRandom.uuid)
binding.confirm_base!(base_token: nil, browser_digest: binding.base_browser_digest)
name = JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid"
puts [name, sid, issuance.reference].join(9.chr)
`,
  });
  const [name, sid, reference] = (fixture.trimEnd().split("\n").at(-1) ?? "").split("\t");
  if (!name || !sid || !reference || !/^[a-zA-Z0-9_-]+$/u.test(reference)) {
    throw new Error("Telephone signup fixture did not create a browser binding");
  }
  await context.addCookies([
    {
      name,
      value: sid,
      url: railsOrigin,
      httpOnly: true,
      secure: name.startsWith("__Host-"),
      sameSite: "Lax",
    },
  ]);
  const admission = new URL("/ceremony", railsOrigin);
  admission.searchParams.set("entry_ref", reference);
  admission.searchParams.set("ri", "jp");
  await page.goto(admission.href);
  await expect(page).toHaveURL(/\/sign\/up(?:\?|$)/u);

  await page.locator('a[href*="/sign/up/telephone/new"]').click();
  await page.locator('input[name="telephone"]').fill(`+8190${randomInt(10_000_000, 99_999_999)}`);
  await page.locator('input[type="checkbox"][name="confirm_policy"]').check();
  await expect(page.locator('input[name="cf-turnstile-response"]')).toHaveValue("e2e-turnstile");
  await page.locator('form[action="/sign/up/telephone"] [type="submit"]').click();
  await expect(page).toHaveURL(/\/sign\/up\/check\/telephone\/otp(?:\?|$)/u);

  // The local SMS adapter does not send messages. Rotate this one fixture's pending OTP so the
  // browser still verifies through the real public form.
  const otp = execFileSync("bundle", ["exec", "bin/rails", "runner", "-"], {
    encoding: "utf8",
    input: `
binding = ClientAuthAdmissionBinding.find_by!(entry_ref: ${JSON.stringify(reference)})
ceremony = ClientAuthCeremonySession.find(binding.admitted_auth_ceremony_session_id)
transaction = ClientTelephoneCeremonyTransaction.find_by!(
  operation: "sign_up", surface: "app", actor_ref: ceremony.authorization_transaction_ref,
  session_ref: ceremony.sid_digest,
)
puts transaction.reissue_telephone_otp!
`,
  })
    .trimEnd()
    .split("\n")
    .at(-1);
  if (!otp || !/^\d{6}$/u.test(otp)) {
    throw new Error("Telephone signup fixture did not issue a valid test OTP");
  }
  await page.locator('input[name="otp_code"]').fill(otp);
  await expect(page.locator('input[name="cf-turnstile-response"]')).toHaveValue("e2e-turnstile");
  await page
    .locator('form[action="/sign/up/requirements/telephone/otp"] button[value="patch"]')
    .click();
  await expect(page).toHaveURL(/\/sign\/up\/check\/telephone\/birthdate(?:\?|$)/u);

  await page.locator('input[name="birthdate"]').fill("1990-01-01");
  await page
    .locator(
      'form.auth-app-fields[action="/sign/up/requirements/telephone/birthdate"] [type="submit"]',
    )
    .click();
  await expect(page).toHaveURL(/\/sign\/up\/check\/telephone\/passkey(?:\?|$)/u);

  expect(await page.evaluate(() => window.isSecureContext)).toBe(true);
  const cdp = await context.newCDPSession(page);
  await cdp.send("WebAuthn.enable");
  const { authenticatorId } = await cdp.send("WebAuthn.addVirtualAuthenticator", {
    options: {
      protocol: "ctap2",
      transport: "internal",
      hasResidentKey: true,
      hasUserVerification: true,
      isUserVerified: true,
      automaticPresenceSimulation: true,
    },
  });

  try {
    const path = "/sign/up/requirements/telephone/passkey";
    const options = page.waitForResponse((response) => new URL(response.url()).pathname === path);
    await page.locator("[data-webauthn-begin]").click();
    expect((await options).status()).toBe(200);
    const result = page.locator("[data-webauthn-result]");
    await expect(result).toBeEnabled();

    const accepted = page.waitForResponse(
      (response) =>
        response.request().isNavigationRequest() && new URL(response.url()).pathname === path,
    );
    await result.click();
    const response = await accepted;
    expect(response.status()).toBe(303);
    expect(response.headers()["location"]).toMatch(/\/sign\/in(?:\?|$)/u);
    expect(response.request().method()).toBe("POST");
    expect(new URLSearchParams(response.request().postData() ?? "").get("_method")).toBe("patch");
  } finally {
    await cdp.send("WebAuthn.removeVirtualAuthenticator", { authenticatorId });
    await cdp.detach();
  }
});
