import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";

import { expect, test } from "./auth-flow-fixtures";
import { orgRailsOrigin, railsOrigin } from "./settings";

for (const [realm, origin] of [
  ["app", railsOrigin],
  ["org", orgRailsOrigin],
] as const) {
  test(`${realm} step-up verifies a virtual passkey through the native result form`, async ({
    context,
    page,
  }) => {
    const runId = process.env["VALKEY_NAMESPACE_RUN_ID"];
    if (!runId || !/^rails-e2e-[0-9a-f-]{36}$/u.test(runId)) {
      throw new Error("Missing isolated Rails E2E run ID");
    }
    const seeds: unknown = JSON.parse(
      readFileSync(`tmp/e2e-rails/${runId}/webauthn-seeds.json`, "utf8"),
    );
    const seedKey = realm === "app" ? "appStepUp" : "orgStepUp";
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
      credential.rpId !== new URL(origin).hostname ||
      !("userHandle" in credential) ||
      typeof credential.userHandle !== "string" ||
      !("privateKey" in credential) ||
      typeof credential.privateKey !== "string"
    ) {
      throw new Error("Virtual credential does not match the step-up realm");
    }

    const output = execFileSync("bundle", ["exec", "bin/rails", "runner", "-"], {
      encoding: "utf8",
      input: `
realm = ${JSON.stringify(realm)}
transaction_model, session_model, subject, resource = {
  "app" => [ClientStepUpCeremonyTransaction, ClientAuthCeremonySession, "passkey-e2e-user-0001", "client"],
  "org" => [OperatorStepUpCeremonyTransaction, OperatorAuthCeremonySession, "01ARZ3NDEKTSV4RR", "operator"]
}.fetch(realm)
transaction = transaction_model.create_transaction!(
  actor_ref: subject, session_ref: PublicId.generate, required_scope: "oidc_authorization",
  allowed_methods: %w(passkey),
)
_, sid = session_model.rotate_and_admit!(
  admission_purpose: "step_up_handoff", step_up_ceremony_transaction_ref: transaction.transaction_id,
)
cookie_name = JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid"
puts [cookie_name, sid, transaction.transaction_id, OidcIssuer.for_resource_type(resource)].join("\\t")
`,
    });
    const [name, value, transactionId, issuer] = output.trimEnd().split("\n").at(-1)!.split("\t");
    if (!name || !value || !transactionId || !issuer) {
      throw new Error("Step-up fixture did not produce its browser binding");
    }
    await context.addCookies([
      {
        name,
        value,
        url: origin,
        httpOnly: true,
        secure: name.startsWith("__Host-"),
        sameSite: "Lax",
      },
    ]);
    const completion = new URL("/verification/completion", issuer);
    completion.searchParams.set("transaction_id", transactionId);
    await page.route(
      (url) => url.href === completion.href,
      (route) => route.abort("blockedbyclient"),
    );
    const showResponse = await page.goto(new URL("/verification", origin).href);
    expect(showResponse?.status()).toBe(200);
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
      const optionsResponse = page.waitForResponse(
        (response) => new URL(response.url()).pathname === "/verification/passkey/options",
      );
      const result = page.locator("[data-webauthn-result]");
      if (realm === "app") {
        await expect(result).toHaveCount(0);
      }

      const accepted = page.waitForResponse(
        (response) =>
          response.request().method() === "POST" &&
          new URL(response.url()).pathname === "/verification/passkey",
      );
      await page.locator("[data-webauthn-begin]").click();
      expect((await optionsResponse).status()).toBe(200);
      if (realm === "org") {
        await expect(result).toBeEnabled();
        await result.click();
      }
      const response = await accepted;
      expect(response.status()).toBe(303);
      expect(response.headers()["location"]).toBe(completion.href);
      expect(response.request().isNavigationRequest()).toBe(true);
    } finally {
      await cdp.send("WebAuthn.removeVirtualAuthenticator", { authenticatorId });
      await cdp.detach();
    }
  });
}
