import { execFileSync } from "node:child_process";
import { randomUUID } from "node:crypto";

import type { BrowserContext, Page } from "playwright/test";

import { expect, test } from "./auth-flow-fixtures";
import { railsOrigin } from "./settings";

async function openAppAdmission(
  context: BrowserContext,
  page: Page,
  intent: "sign_up" | "sign_in",
) {
  const rubyFixture = `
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
  entry_intent: "${intent}",
)
binding = BaseAuthAdmissionCoordinator.find_admission_binding!(surface: "app", reference: issuance.reference)
auth_session, raw_sid = ClientAuthCeremonySession.issue!
binding.attach_auth_session!(auth_session:, confirmation_ref: SecureRandom.uuid)
binding.confirm_base!(base_token: nil, browser_digest: binding.base_browser_digest)
STDOUT.write(["auth_sid", raw_sid, issuance.reference].join(9.chr) + 10.chr)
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
  const [cookieName, rawSid, entryRef] = fixtureOutput.trimEnd().split("\n").pop()!.split("\t");
  expect(cookieName).toBeTruthy();
  expect(rawSid).toBeTruthy();
  expect(entryRef).toBeTruthy();
  await context.addCookies([
    {
      name: cookieName!,
      value: rawSid!,
      url: railsOrigin,
      httpOnly: true,
      secure: cookieName!.startsWith("__Host-"),
      sameSite: "Lax",
    },
  ]);

  const entry = new URL("/ceremony", railsOrigin);
  entry.searchParams.set("entry_ref", entryRef!);
  entry.searchParams.set("ri", "jp");
  await page.goto(entry.href);
  return entryRef!;
}

test("browser Back and Forward preserve the active App email OTP without resending", async ({
  page,
  context,
}) => {
  test.setTimeout(30_000);
  await openAppAdmission(context, page, "sign_up");
  await expect(page).toHaveURL(/\/sign\/up(?:\?|$)/u);
  await page.locator('a[href*="/sign/up/email/new"]').click();
  await page.locator('input[name="email"]').fill(`history-${randomUUID()}@example.test`);
  const consent = page.locator('input[name="confirm_policy"][value="1"]');
  await page.getByText("利用規約に同意する", { exact: true }).click();
  await expect(consent).toBeChecked();
  await expect(page.locator('input[name="cf-turnstile-response"]')).toHaveValue("e2e-turnstile");
  const emailEntryUrl = page.url();
  const otpStep = page.waitForURL(
    (url) => url.pathname.includes("/sign/up/requirements/email/otp"),
    {
      waitUntil: "domcontentloaded",
    },
  );
  await page.getByRole("button", { name: "確認コードを送信" }).click();
  await otpStep;
  await expect(page.locator('input[name="otp_code"]')).toBeVisible();

  const requests: string[] = [];
  page.on("request", (request) => requests.push(request.method()));
  const backResponse = await page.goBack({ waitUntil: "domcontentloaded" });

  expect(backResponse?.status()).toBe(200);
  expect(backResponse?.headers()["cache-control"]).toContain("no-store");
  expect(backResponse?.request().redirectedFrom()?.url()).toBe(emailEntryUrl);
  await expect(page).toHaveURL(/\/sign\/up\/check\/email\/otp/u);
  await expect(page.locator('input[name="otp_code"]')).toBeVisible();
  const forwardResponse = await page.goForward({ waitUntil: "domcontentloaded" });
  expect(forwardResponse?.status()).toBe(200);
  expect(forwardResponse?.headers()["cache-control"]).toContain("no-store");
  await expect(page).toHaveURL(/\/sign\/up\/check\/email\/otp/u);
  await expect(page.locator('input[name="otp_code"]')).toBeVisible();
  await expect(page.locator('input[name="email"]')).toHaveCount(0);
  expect(requests.every((method) => method === "GET" || method === "HEAD")).toBe(true);
});

test("an already-open App sign-in form expires on its next GET at the database deadline", async ({
  page,
  context,
}) => {
  test.setTimeout(30_000);
  const entryRef = await openAppAdmission(context, page, "sign_in");
  await expect(page).toHaveURL(/\/sign\/in(?:\?|$)/u);
  await page.locator('a[href*="/sign/in/email/new"]').click();
  await expect(page.locator('input[name="email"]')).toBeVisible();

  const expireFixture = `
binding = ClientAuthAdmissionBinding.find_by!(entry_ref: "${entryRef}")
binding.update_column(:curfew_at, ClientAuthAdmissionBinding.database_now)
STDOUT.write("expired")
`;
  const fixtureOutput = execFileSync("bundle", ["exec", "bin/rails", "runner", "-"], {
    encoding: "utf8",
    input: expireFixture,
    env: {
      ...process.env,
      RAILS_ENV: "test",
      RACK_ENV: "test",
      UMAXICA_RUNTIME_ROLE: "shared",
      VALKEY_NAMESPACE_WORKER_ID: "browser",
    },
  });
  expect(fixtureOutput.trim()).toBe("expired");

  const response = await page.reload({ waitUntil: "domcontentloaded" });
  expect(response?.status()).toBe(410);
  expect(response?.headers()["cache-control"]).toContain("no-store");
  expect(response?.headers()["location"]).toBeUndefined();
  await expect(page.locator('input[name="email"]')).toHaveCount(0);
  await expect(
    page.getByText(
      "サインインの有効期限が切れました。ご利用中のサービスに戻り、もう一度サインインをやり直してください。",
      { exact: true },
    ),
  ).toBeVisible();
});

test("browser Back refuses an old App email form without affecting a new tab", async ({
  page,
  context,
}) => {
  await openAppAdmission(context, page, "sign_in");
  await expect(page).toHaveURL(/\/sign\/in(?:\?|$)/u);
  await page.locator('a[href*="/sign/in/email/new"]').click();
  const form = page.locator('input[name="email"]');
  await expect(form).toBeVisible();

  await page.getByRole("link", { name: "もどる" }).click();
  const newTab = await context.newPage();
  await openAppAdmission(context, newTab, "sign_in");
  await expect(newTab).toHaveURL(/\/sign\/in(?:\?|$)/u);

  const response = await page.goBack({ waitUntil: "domcontentloaded" });
  expect(response?.status()).toBe(410);
  expect(response?.headers()["cache-control"]).toContain("no-store");
  expect(response?.headers()["location"]).toBeUndefined();
  await expect(page.getByText("この操作はできません", { exact: true })).toBeVisible();
  await expect(form).toHaveCount(0);
  expect(
    (await response?.headersArray())?.some((header) => header.name.toLowerCase() === "set-cookie"),
  ).toBe(false);

  await newTab.locator('a[href*="/sign/in/email/new"]').click();
  await expect(newTab.locator('input[name="email"]')).toBeVisible();
});

test("browser Back after APP sign-in Email OTP refuses the Flow-less address entry", async ({
  page,
  context,
}) => {
  test.setTimeout(90_000);
  const rubyFixture = `
require Rails.root.join("test/support/oidc_test_entry").to_s
address = "history-sign-in-#{SecureRandom.hex(12)}@example.test"
client = Client.create!(
  security_mode_id: SecurityModeConfigurable::NORMAL,
  status_id: ClientStatus::ACTIVE,
  birthdate: Date.new(1990, 1, 1),
)
contact = client.client_emails.create!(
  address:, user_email_status_id: ClientEmailStatus::VERIFIED,
)
contact.finalize_binding!
issuance = OidcTestEntry.issue!(
  surface: "app", intent: "sign_in", base_browser_nonce: SecureRandom.urlsafe_base64(32), base_token: nil,
)
binding = BaseAuthAdmissionCoordinator.find_admission_binding!(surface: "app", reference: issuance.reference)
auth_session, raw_sid = ClientAuthCeremonySession.issue!
binding.attach_auth_session!(auth_session:, confirmation_ref: SecureRandom.uuid)
binding.confirm_base!(base_token: nil, browser_digest: binding.base_browser_digest)
payload = BaseAuthAdmissionCoordinator.consume_entry_reference!(
  reference: issuance.reference, surface: "app", expected_intent: "sign_in", binding:, raw_auth_sid: raw_sid,
)
admitted_session, admitted_sid = ClientAuthCeremonySession.rotate_and_admit!(
  admission_purpose: payload.fetch("purpose"), previous_raw_sid: raw_sid,
  authorization_transaction_ref: issuance.transaction.transaction_id, expires_at: binding.expires_at,
)
binding.redeem!(auth_session:, admitted_auth_session: admitted_session)
cookie_name = JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid"
STDOUT.write([cookie_name, admitted_sid, address].join(9.chr) + 10.chr)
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
  const [cookieName, rawSid, emailAddress] = fixtureLine!.split("\t");
  expect(cookieName).toBeTruthy();
  expect(rawSid).toBeTruthy();
  expect(emailAddress).toContain("@example.test");
  await context.addCookies([
    {
      name: cookieName!,
      value: rawSid!,
      url: railsOrigin,
      httpOnly: true,
      secure: cookieName!.startsWith("__Host-"),
      sameSite: "Lax",
    },
  ]);

  await page.goto(`${railsOrigin}/sign/in?ri=jp`);
  await page.locator('a[href*="/sign/in/email/new"]').click();
  await page.locator('input[name="client_email[address]"]').fill(emailAddress!);
  await expect(page.locator('input[name="cf-turnstile-response"]')).toHaveValue("e2e-turnstile");
  const emailEntryUrl = page.url();
  const otpStep = page.waitForURL((url) => url.pathname.includes("/sign/in/email/edit"), {
    waitUntil: "domcontentloaded",
  });
  await page.locator("form button[type=submit]").click();
  await otpStep;
  await expect(page.locator('input[name="client_email[pass_code]"]')).toBeVisible();

  const phaseRefusal = await page.goBack({ waitUntil: "domcontentloaded" });
  expect(phaseRefusal).not.toBeNull();
  expect(phaseRefusal!.request().method()).toBe("GET");
  expect(phaseRefusal!.status()).toBe(409);
  expect(page.url()).toBe(emailEntryUrl);
  expect(await phaseRefusal!.text()).toBe(
    "この画面は古くなっています。最初からやり直してください。",
  );
  const responseHeaders = await phaseRefusal!.headersArray();
  const headerNames = responseHeaders.map((header) => header.name.toLowerCase());
  const setCookie = responseHeaders
    .filter((header) => header.name.toLowerCase() === "set-cookie")
    .map((header) => header.value)
    .join("\n");
  expect(phaseRefusal!.headers()["cache-control"]).toContain("no-store");
  expect(phaseRefusal!.headers()["location"]).toBeUndefined();
  expect(setCookie).not.toMatch(
    /(?:__Host-session|session|__Host-auth_sid|auth_sid|__Host-auth_access|auth_access|__Host-auth_refresh|auth_refresh)=/iu,
  );
  expect(headerNames).not.toContain("secure-session-challenge");
  expect(headerNames).not.toContain("secure-session-registration");
  expect(headerNames).not.toContain("sec-session-challenge");
  expect(headerNames).not.toContain("sec-session-registration");
  await page.goForward({ waitUntil: "domcontentloaded" });
  await expect(page.locator('input[name="client_email[pass_code]"]')).toBeVisible();
});
