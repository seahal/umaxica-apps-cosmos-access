import { randomBytes } from "node:crypto";

import { expect, test } from "./auth-flow-fixtures";
import { railsOrigin } from "./settings";

test("settings registers a virtual passkey through the native result form", async ({ page }) => {
  const admission = new URL("/verification/registration/passkey/new", railsOrigin);
  admission.searchParams.set("attempt_ref", randomBytes(32).toString("base64url"));
  await page.goto(admission.href);
  await page.locator('form[action="/verification/registration/passkey"] [type="submit"]').click();
  await expect(page).toHaveURL(new URL(admission.pathname, railsOrigin).href);
  expect(await page.evaluate(() => window.isSecureContext)).toBe(true);

  const cdp = await page.context().newCDPSession(page);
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
    const completion = "https://www.umaxica.app/identity/passkey/enrollment/completion";
    await page.route(`${completion}**`, (route) => route.abort("blockedbyclient"));

    let optionsRequests = 0;
    let releaseOptions: (() => void) | undefined;
    const holdOptions = new Promise<void>((resolve) => {
      releaseOptions = resolve;
    });
    const optionsRequested = page.waitForRequest("**/verification/registration/passkey/options");
    await page.route("**/verification/registration/passkey/options", async (route) => {
      optionsRequests += 1;
      await holdOptions;
      await route.fallback();
    });

    const begin = page.locator("[data-webauthn-begin]");
    const result = page.locator("[data-webauthn-result]");
    const optionsResponse = page.waitForResponse(
      (response) =>
        new URL(response.url()).pathname === "/verification/registration/passkey/options",
    );
    try {
      await begin.click();
      await optionsRequested;
      await expect(begin).toBeDisabled();
      await begin.dispatchEvent("click");
      await expect(result).toBeDisabled();
    } finally {
      releaseOptions?.();
    }
    expect((await optionsResponse).status()).toBe(200);
    await expect(result).toBeEnabled();
    expect(optionsRequests).toBe(1);
    const { credentials } = await cdp.send("WebAuthn.getCredentials", { authenticatorId });
    expect(credentials).toHaveLength(1);

    const accepted = page.waitForResponse(
      (response) =>
        response.request().method() === "POST" &&
        new URL(response.url()).pathname === "/verification/registration/passkey",
    );
    await result.click();
    const response = await accepted;
    expect(response.status()).toBe(303);
    expect(response.headers()["location"]).toMatch(
      /^https:\/\/www\.umaxica\.app\/identity\/passkey\/enrollment\/completion\?result_ref=[0-9a-f]{64}$/u,
    );
    expect(response.request().isNavigationRequest()).toBe(true);
    expect(response.request().headers()["content-type"]).toContain(
      "application/x-www-form-urlencoded",
    );
  } finally {
    await cdp.send("WebAuthn.removeVirtualAuthenticator", { authenticatorId });
    await cdp.detach();
  }
});
