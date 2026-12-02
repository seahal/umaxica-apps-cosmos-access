// Use only the dedicated loopback proxy. Do not trace, screenshot or print browser secrets.
import { chromium } from "playwright";
import { readFileSync } from "node:fs";
import { execFileSync } from "node:child_process";
import { createHash, randomInt, X509Certificate } from "node:crypto";

const origins = {
  base: "https://www.umaxica.app",
  auth: "https://auth.umaxica.app",
  visa: "https://visa.umaxica.app",
};
const method = process.argv[3] ?? "telephone";
if (!["telephone", "email"].includes(method)) throw new Error("Unsupported registration method");
const scenario = process.argv[4] ?? "complete";
if (!["complete", "cancel"].includes(scenario)) {
  throw new Error("Unsupported registration scenario");
}
const requirements = `/sign/up/requirements/${method}`;
const allowed = new Set(Object.values(origins));
if (method === "email") allowed.add("https://jump.umaxica.net");
const cert = new X509Certificate(readFileSync(process.argv[2]));
const pin = createHash("sha256").update(cert.publicKey.export({ type: "spki", format: "der" })).digest("base64");
const railsMode = method === "email" ? "development" : "test";
const observe = (action, value) => execFileSync("direnv", [
  "exec", ".", "env", "-u", "RAILS_MASTER_KEY", `RAILS_ENV=${railsMode}`, `RACK_ENV=${railsMode}`,
  "bundle", "exec", "ruby", "scripts/registration-e2e/observe.rb",
], { input: `${action}\n${value}`, encoding: "utf8", stdio: ["pipe", "pipe", "pipe"], timeout: 20000 });
const browser = await chromium.launch({
  headless: true,
  // Leave Chromium's Back/Forward Cache available for the history scenario.
  ignoreDefaultArgs: scenario === "cancel" ? ["--disable-back-forward-cache"] : [],
  proxy: { server: "http://127.0.0.1:3293" },
  args: ["--disable-background-networking", `--ignore-certificate-errors-spki-list=${pin}`],
});
try {
  const context = await browser.newContext({ serviceWorkers: "block" });
  await context.route("**/*", async (route) => {
    const url = new URL(route.request().url());
    if (url.origin === "https://challenges.cloudflare.com" && url.pathname === "/turnstile/v0/api.js") {
      await route.fulfill({
        contentType: "application/javascript",
        body: `
          function provideLocalResponses() {
            document.querySelectorAll(".cf-turnstile").forEach((widget) => {
              const input = document.createElement("input");
              input.type = "hidden";
              input.name = "cf-turnstile-response";
              input.value = "registration-e2e";
              widget.append(input);
            });
          }
          if (document.readyState === "loading") {
            document.addEventListener("DOMContentLoaded", provideLocalResponses, { once: true });
          } else {
            provideLocalResponses();
          }
          window.turnstile = {
            render(_element, options) {
              window.setTimeout(() => options.callback?.("registration-e2e"), 0);
              return "local-fixture";
            },
            execute() {}, remove() {}, reset() {},
          };
        `,
      });
      return;
    }
    if (!allowed.has(url.origin)) await route.abort("blockedbyclient");
    else await route.continue();
  });
  const page = await context.newPage();
  page.on("response", (response) => {
    if (!response.request().isNavigationRequest()) return;
    const url = new URL(response.url());
    console.log(response.request().method(), url.hostname, url.pathname.replace(/[A-Za-z0-9_-]{18,}/gu, "[ref]"),
      response.status());
  });
  const response = await page.goto(`${origins.base}/sign`, { waitUntil: "domcontentloaded" });
  if (response?.status() !== 200) throw new Error("Base sign entry did not open");
  await page.locator('form[method="post"] input[type="submit"]').first().click();
  await page.waitForLoadState("domcontentloaded");
  await page.waitForURL((url) => url.origin === origins.auth && ["/sign/in", "/sign/up"].includes(url.pathname),
    { timeout: 10000 });
  if (new URL(page.url()).pathname === "/sign/in") {
    await page.locator('form[action^="/sign/toggle"] button[type="submit"]').click();
    await page.waitForURL((url) => url.origin === origins.auth && url.pathname === "/sign/up", { timeout: 10000 });
  }
  await page.locator(`a[href^="/sign/up/${method}/new"]`).click();
  const suffix = randomInt(10_000_000, 100_000_000);
  const contact = method === "email" ? `registration-${suffix}@example.com` : `+8190${suffix}`;
  await page.locator(`input[name="${method}"]`).fill(contact);
  await page.locator('input[type="checkbox"][name="confirm_policy"]').check();
  await page.locator('input[name="cf-turnstile-response"]').waitFor({ state: "attached" });
  await page.locator(`form[action^="/sign/up/${method}"] input[type="submit"]`).click();
  await page.waitForURL((url) => url.pathname === `${requirements}/otp`);
  let returnedToSignIn = false;
  if (scenario === "cancel") {
    await confirmCancellation();
  } else {
    await completeRegistration();
  }

  async function confirmCancellation() {
    const oldStep = new URL(page.url());
    if (!oldStep.searchParams.get("fb")) throw new Error("Missing original phase binding");
    const isAuthLocator = ({ name }) => ["auth_sid", "__Host-auth_sid"].includes(name);
    if (!(await context.cookies(origins.auth)).some(isAuthLocator)) {
      throw new Error("Missing Auth locator before cancellation");
    }
    await page.locator('button[popovertarget="auth-app-cancel-confirm"]').first().click();
    const navigation = (result, origin, path) => {
      const url = new URL(result.url());
      return result.request().isNavigationRequest() && url.origin === origin && url.pathname === path;
    };
    const [cancel, visa, callback] = await Promise.all([
      page.waitForResponse((result) => navigation(result, origins.auth, oldStep.pathname) &&
        result.request().method() === "POST"),
      page.waitForResponse((result) => navigation(result, origins.visa, "/oidc/cancellation")),
      page.waitForResponse((result) => navigation(result, origins.base, "/oidc/callback")),
      page.locator('#auth-app-cancel-confirm form [type="submit"]').click(),
    ]);
    if (cancel.status() !== 303 || visa.status() !== 303 || callback.status() !== 303 ||
        new URL(callback.url()).searchParams.get("error") !== "access_denied") {
      throw new Error("Expected Auth and Visa cancellation redirects and RP access_denied");
    }
    const transaction = new URL(visa.url()).searchParams.get("transaction_ref");
    if (!transaction) throw new Error("Missing cancelled transaction reference");
    await page.waitForURL((url) => url.origin === origins.base && url.pathname === "/sign/interruption");
    if ((await context.cookies(origins.auth)).some(isAuthLocator)) {
      throw new Error("Auth locator survived cancellation");
    }

    const refused = (result) => result?.status() === 410;
    const otpForm = page.locator('input[name="otp_code"]');
    let backRefused = false;
    for (let step = 0; step < 4; step += 1) {
      const back = await page.goBack({ waitUntil: "domcontentloaded" });
      if (page.url() !== oldStep.href) continue;
      if (!refused(back) || await otpForm.count()) {
        throw new Error("Browser Back exposed the cancelled OTP step");
      }
      backRefused = true;
      console.log("Back navigation refused", back.status());
      break;
    }
    if (!backRefused) throw new Error("Browser Back did not reach the cancelled OTP history entry");

    for (const url of [oldStep.href, `${origins.auth}/sign/up`]) {
      const replay = await page.goto(url, { waitUntil: "domcontentloaded" });
      if (!refused(replay) || await otpForm.count()) throw new Error("Cancelled Auth URL was not refused");
      console.log("Direct navigation refused", new URL(url).pathname, replay.status());
    }
    if (!observe(`cancel_${method}`, `${transaction} ${contact}`).includes("CANCELLATION_CONFIRMED")) {
      throw new Error("Cancellation states were not persisted");
    }
    console.log("Cancellation and stale navigation refusals confirmed");
  }

  async function completeRegistration() {
    const otp = observe(`${method}_otp`, contact).match(/^LOCAL_OTP=(\d{6})$/mu)?.[1];
    if (!otp) throw new Error("Expected a test OTP");
    await page.locator('input[name="otp_code"]').fill(otp);
    await page.locator('input[name="cf-turnstile-response"]').waitFor({ state: "attached" });
    await page.locator('button[name="_method"][value="patch"]').click();
    await page.waitForURL((url) => url.pathname === `${requirements}/birthdate`);
    await page.locator('input[name="birthdate"]').fill("1990-01-01");

    page.on("response", (result) => {
      const url = new URL(result.url());
      if (result.request().isNavigationRequest() && url.origin === origins.auth && url.pathname === "/sign/in") {
        returnedToSignIn = true;
      }
    });
    if (method === "email") {
      const governance = page.waitForResponse((result) => {
        const url = new URL(result.url());
        return url.origin === origins.auth && url.pathname === "/sign/up/guard/email" &&
          url.searchParams.has("h") && !url.searchParams.has("rt");
      }, { timeout: 15000 });
      const handoff = page.waitForResponse((result) => new URL(result.url()).pathname === "/sign/oidc/handoff",
        { timeout: 15000 });
      const visa = page.waitForResponse((result) => new URL(result.url()).origin === origins.visa &&
        new URL(result.url()).pathname === "/oidc/result", { timeout: 15000 });
      const submit = Promise.all([
        page.waitForResponse((result) => {
          const url = new URL(result.url());
          return url.origin === origins.auth && url.pathname === `${requirements}/birthdate` &&
            result.request().method() === "POST";
        }),
        page.locator('form.auth-app-fields [type="submit"]').click(),
      ]).then(([result]) => {
        if (result.status() !== 303) throw new Error(`Email birthdate submission returned HTTP ${result.status()}`);
      });
      const [authResult, visaResult, answer] = await Promise.all([handoff, visa, governance, submit]);
      if (answer.status() !== 303) throw new Error("Auth did not accept the Governance answer");
      // Auth has verified this signature and ceremony binding. Observe only its
      // epoch, in memory, to compare with the persisted Auth and Visa records.
      const h2 = new URL(answer.url()).searchParams.get("h");
      const claims = JSON.parse(Buffer.from(h2.split(".")[1], "base64url").toString("utf8"));
      if (claims.rsn !== "completed" || claims.mth !== "email" ||
          !Number.isSafeInteger(claims.aep) || claims.aep < 0) {
        throw new Error("Governance answer did not carry an Email registration epoch");
      }
      await confirmIssuance(authResult, visaResult, "email", claims.aep);
    } else {
      await page.locator('form.auth-app-fields [type="submit"]').click();
      await page.waitForURL((url) => url.pathname === `${requirements}/passkey`);
      const cdp = await context.newCDPSession(page);
      await cdp.send("WebAuthn.enable");
      await cdp.send("WebAuthn.addVirtualAuthenticator", { options: {
        protocol: "ctap2", transport: "internal", hasResidentKey: true, hasUserVerification: true,
        isUserVerified: true, automaticPresenceSimulation: true,
      } });
      await page.locator("[data-webauthn-begin]").click();
      const handoff = page.waitForResponse((result) => new URL(result.url()).pathname === "/sign/oidc/handoff");
      const visa = page.waitForResponse((result) => new URL(result.url()).origin === origins.visa &&
        new URL(result.url()).pathname === "/oidc/result");
      await page.locator("[data-webauthn-result]").click();
      await confirmIssuance(await handoff, await visa, "passkey");
    }
  }

  async function confirmIssuance(authResult, visaResponse, expectedMethod, epoch = 0) {
    if (authResult.status() !== 303) throw new Error("Auth handoff did not redirect");
    if (visaResponse.status() !== 303) throw new Error("Visa did not accept the Auth result");
    const reference = new URL(visaResponse.url()).searchParams.get("transaction_ref");
    if (!reference) throw new Error("Visa result has no transaction reference");
    await page.waitForLoadState("domcontentloaded");
    const delivery = page.locator('form[action*="/session_delivery"] [type="submit"]');
    if (await delivery.isVisible()) await delivery.click();
    await page.waitForLoadState("domcontentloaded");
    if (!observe(`root_${expectedMethod}`, `${reference} ${epoch}`).includes("VISA_ROOT_CONFIRMED")) {
      throw new Error("Visa root was not persisted");
    }
    if (returnedToSignIn) throw new Error("Registration returned to Sign In");
    console.log("Visa root issuance and epoch confirmed", epoch);
  }

} catch (error) {
  const safeMessage = /^(?:Email birthdate submission returned HTTP [1-5][0-9]{2}|Missing original phase binding|Missing Auth locator before cancellation|Expected Auth and Visa cancellation redirects and RP access_denied|Missing cancelled transaction reference|Auth locator survived cancellation|Browser Back exposed the cancelled OTP step|Browser Back did not reach the cancelled OTP history entry|Cancelled Auth URL was not refused|Cancellation states were not persisted)$/u;
  console.error("Registration browser check stopped", safeMessage.test(error.message) ? error.message : error.name);
  process.exitCode = 1;
} finally {
  await browser.close();
}
