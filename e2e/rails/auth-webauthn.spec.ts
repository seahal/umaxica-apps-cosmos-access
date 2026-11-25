import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";

import type { BrowserContext, Page } from "playwright/test";

import { expect, test } from "./auth-flow-fixtures";
import { orgRailsOrigin, railsOrigin } from "./settings";

test.use({ stopAtPasskeyHandoff: true });

async function openSignInAdmission(
  context: BrowserContext,
  page: Page,
  realm: "app" | "org",
  origin: string,
) {
  const rubyFixture = `
realm = ${JSON.stringify(realm)}
resource = (realm == "app") ? "client" : "operator"
client = OidcClientRegistry.find!("base-#{realm}-ww")
transaction = OidcAuthorizationTransactionCoordinator.issue!(
  surface: realm, intent: (realm == "app") ? "authentication" : "sign_in", params: {
    client_id: client.client_id, redirect_uri: client.redirect_uris_by_realm.fetch(resource).first,
    response_type: "code", scope: "openid", state: SecureRandom.urlsafe_base64(32),
    nonce: SecureRandom.urlsafe_base64(32), code_challenge: SecureRandom.urlsafe_base64(32),
    code_challenge_method: "S256",
  },
).transaction
par_context = (realm == "app") ? ClientOidcParContext : OperatorOidcParContext
par_context.create!(
  transaction_id: transaction.id, issuer: OidcIssuer.for_resource_type(resource), realm:,
  dpop_jkt: SecureRandom.urlsafe_base64(32), prompt: "omitted", max_age: -1,
  browser_digest: SecureRandom.random_bytes(32),
)
issuance = BaseAuthAdmissionCoordinator.issue_handoff!(
  transaction:, base_browser_nonce: SecureRandom.urlsafe_base64(32), base_token: nil,
  entry_intent: "sign_in",
)
binding = BaseAuthAdmissionCoordinator.find_admission_binding!(surface: realm, reference: issuance.reference)
session_class = (realm == "app") ? ClientAuthCeremonySession : OperatorAuthCeremonySession
auth_session, raw_sid = session_class.issue!
binding.attach_auth_session!(auth_session:, confirmation_ref: SecureRandom.uuid)
binding.confirm_base!(base_token: nil, browser_digest: binding.base_browser_digest)
cookie_name = JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid"
STDOUT.write([cookie_name, raw_sid, issuance.reference].join(9.chr) + 10.chr)
`;
  const fixtureOutput = execFileSync("bundle", ["exec", "bin/rails", "runner", "-"], {
    encoding: "utf8",
    input: rubyFixture,
    env: {
      ...process.env,
      RAILS_ENV: "test",
      RACK_ENV: "test",
      UMAXICA_RUNTIME_ROLE: "shared",
      VALKEY_NAMESPACE_WORKER_ID: "browser",
    },
  });
  const fixtureLine = fixtureOutput.trimEnd().split("\n").pop();
  expect(fixtureLine).toBeDefined();
  const [cookieName, rawSid, entryRef] = fixtureLine!.split("\t");
  expect(cookieName).toBeTruthy();
  expect(rawSid).toBeTruthy();
  expect(entryRef).toBeTruthy();
  await context.addCookies([
    {
      name: cookieName!,
      value: rawSid!,
      url: origin,
      httpOnly: true,
      secure: cookieName!.startsWith("__Host-"),
      sameSite: "Lax",
    },
  ]);

  const entry = new URL("/ceremony_bindings", origin);
  entry.searchParams.set("entry_ref", entryRef!);
  entry.searchParams.set("ri", "jp");
  const response = await page.goto(entry.href);
  expect(response?.status()).toBe(200);
  return entryRef!;
}

function readVirtualCredential(seedKey: "appSignIn" | "orgSignIn", origin: string) {
  const runId = process.env["VALKEY_NAMESPACE_RUN_ID"];
  if (
    !runId ||
    !/^rails-e2e-[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/iu.test(runId)
  ) {
    throw new Error("Missing isolated Rails E2E run ID");
  }
  const seeds: unknown = JSON.parse(
    readFileSync(`tmp/e2e-rails/${runId}/webauthn-seeds.json`, "utf8"),
  );
  if (!seeds || typeof seeds !== "object" || !(seedKey in seeds)) {
    throw new Error("Missing virtual credential fixture");
  }
  const credential: unknown = Reflect.get(seeds, seedKey);
  if (
    !credential ||
    typeof credential !== "object" ||
    !("credentialId" in credential) ||
    typeof credential.credentialId !== "string" ||
    !("rpId" in credential) ||
    typeof credential.rpId !== "string" ||
    credential.rpId !== new URL(origin).hostname ||
    !("userHandle" in credential) ||
    typeof credential.userHandle !== "string" ||
    !("privateKey" in credential) ||
    typeof credential.privateKey !== "string"
  ) {
    throw new Error("Virtual credential does not match the sign-in realm");
  }
  return {
    credentialId: credential.credentialId,
    rpId: credential.rpId,
    userHandle: credential.userHandle,
    privateKey: credential.privateKey,
  };
}

async function addVirtualCredential(
  context: BrowserContext,
  page: Page,
  credential: ReturnType<typeof readVirtualCredential>,
  userVerified: boolean,
) {
  const cdp = await context.newCDPSession(page);
  await cdp.send("WebAuthn.enable");
  const { authenticatorId } = await cdp.send("WebAuthn.addVirtualAuthenticator", {
    options: {
      protocol: "ctap2",
      transport: "internal",
      hasResidentKey: true,
      hasUserVerification: true,
      isUserVerified: userVerified,
      automaticPresenceSimulation: true,
    },
  });
  await cdp.send("WebAuthn.addCredential", {
    authenticatorId,
    credential: {
      credentialId: Buffer.from(credential.credentialId, "base64url").toString("base64"),
      rpId: credential.rpId,
      userHandle: Buffer.from(credential.userHandle, "base64url").toString("base64"),
      privateKey: credential.privateKey,
      signCount: 0,
      isResidentCredential: true,
    },
  });
  return { cdp, authenticatorId };
}

test("App passkey sign-in maps failed user verification to cancellation", async ({
  context,
  page,
}) => {
  test.setTimeout(60_000);
  const origin = railsOrigin;
  await openSignInAdmission(context, page, "app", origin);
  await expect(page).toHaveURL(/\/sign\/in(?:\?|$)/u);
  await page.locator('a[href*="/sign/in/passkey"]').click();
  await expect(page.locator('input[name="email"]')).toBeVisible();
  await page.locator('input[name="email"]').fill("passkey-e2e@example.test");

  const credential = readVirtualCredential("appSignIn", origin);
  const { cdp, authenticatorId } = await addVirtualCredential(context, page, credential, false);
  const verificationRequests: string[] = [];
  page.on("request", (request) => {
    if (
      request.method() === "POST" &&
      new URL(request.url()).pathname === "/sign/in/passkey/verification"
    ) {
      verificationRequests.push(request.method());
    }
  });
  try {
    const optionsResponse = page.waitForResponse(
      (response) => new URL(response.url()).pathname === "/sign/in/passkey/options",
    );
    await page.locator("[data-webauthn-begin]").click();
    expect((await optionsResponse).status()).toBe(200);
    const cancelledMessage = await page
      .locator("[data-webauthn-mode]")
      .getAttribute("data-webauthn-message-cancelled");
    expect(cancelledMessage).toBeTruthy();
    await expect(page.locator("[data-webauthn-status]")).toHaveText(cancelledMessage!);
    await expect(page.locator("[data-webauthn-begin]")).toBeEnabled();
    await expect(page.locator("[data-webauthn-result]")).toBeDisabled();
    expect(verificationRequests).toEqual([]);
  } finally {
    await cdp.send("WebAuthn.removeVirtualAuthenticator", { authenticatorId });
    await cdp.detach();
  }
});

for (const [realm, origin, seedKey] of [
  ["app", railsOrigin, "appSignIn"],
  ["org", orgRailsOrigin, "orgSignIn"],
] as const) {
  test(`${realm} passkey sign-in submits a verified assertion with the native result form`, async ({
    context,
    page,
  }) => {
    test.setTimeout(60_000);
    await openSignInAdmission(context, page, realm, origin);
    await expect(page).toHaveURL(/\/sign\/in(?:\?|$)/u);
    await page.locator('a[href*="/sign/in/passkey"]').click();
    await expect(page.locator("[data-webauthn-begin]")).toBeVisible();
    expect(await page.evaluate(() => window.isSecureContext)).toBe(true);

    if (realm === "app") {
      await page.locator('input[name="email"]').fill("passkey-e2e@example.test");
    }

    const credential = readVirtualCredential(seedKey, origin);
    const { cdp, authenticatorId } = await addVirtualCredential(context, page, credential, true);

    try {
      const optionsResponse = page.waitForResponse(
        (response) => new URL(response.url()).pathname === "/sign/in/passkey/options",
      );
      await page.locator("[data-webauthn-begin]").click();
      expect((await optionsResponse).status()).toBe(200);
      await expect(page.locator("[data-webauthn-result]")).toBeEnabled();
      const verifiedMessage = await page
        .locator("[data-webauthn-mode]")
        .getAttribute("data-webauthn-message-verified");
      expect(verifiedMessage).toBeTruthy();
      await expect(page.locator("[data-webauthn-status]")).toHaveText(verifiedMessage!);
      await expect(page.locator("#passkey-challenge-id")).not.toHaveValue("");
      await expect(page.locator("#assertion-json")).not.toHaveValue("");

      const submitted = page.waitForResponse(
        (response) =>
          response.request().method() === "POST" &&
          new URL(response.url()).pathname === "/sign/in/passkey/verification",
      );
      await page.locator("[data-webauthn-result]").click();
      const response = await submitted;
      expect(response.status()).toBe(303);
      expect(response.request().isNavigationRequest()).toBe(true);
      const handoff = new URL(response.headers()["location"] ?? "", response.url());
      expect(handoff.origin).toBe(origin);
      expect(handoff.pathname).toBe("/sign/oidc/handoff");
    } finally {
      await cdp.send("WebAuthn.removeVirtualAuthenticator", {
        authenticatorId,
      });
      await cdp.detach();
    }
  });
}
