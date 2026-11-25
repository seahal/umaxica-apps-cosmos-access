import { execFileSync } from "node:child_process";

import type { BrowserContext, Page } from "playwright/test";

import { test as authFlowTest, expect } from "./auth-flow-fixtures";
import { test as publicTest } from "./fixtures";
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

  const entry = new URL("/ceremony_bindings", railsOrigin);
  entry.searchParams.set("entry_ref", entryRef!);
  entry.searchParams.set("ri", "jp");
  return page.goto(entry.href);
}

publicTest("Auth public landing renders the server page", async ({ page }) => {
  const response = await page.goto("/?ri=jp");
  expect(response?.status()).toBe(200);
  // The server response renders the accessible page and navigation before any browser module runs.
  await expect(page.getByRole("heading", { name: "Sign App", exact: true })).toBeVisible();
  await expect(page.getByRole("navigation", { name: "Authentication", exact: true })).toBeVisible();
  await expect(page.getByRole("link", { name: "Sign in", exact: true })).toBeVisible();
  await expect(page.locator('meta[name="csrf-token"]')).toHaveAttribute("content", /\S+/u);
  expect(await page.evaluate(() => "turnstile" in window)).toBe(false);
  await expect(page).toHaveURL("http://auth.app.localhost:3198/?ri=jp");
});

authFlowTest(
  "social sign-in buttons are centered and equal on both pages, themes, and screen widths",
  async ({ page, context }) => {
    const paths = ["/sign/in?ri=jp", "/sign/up?ri=jp"];
    const widths = [375, 1280];

    for (const path of paths) {
      const response = await openAppAdmission(
        context,
        page,
        path.includes("/sign/in") ? "sign_in" : "sign_up",
      );
      expect(response?.status()).toBe(200);
      expect(page.url()).toContain(path.split("?")[0]);

      for (const width of widths) {
        await page.setViewportSize({ width, height: 900 });

        for (const colorScheme of ["light", "dark"] as const) {
          await page.emulateMedia({ colorScheme });

          const buttons = page.locator(".auth-app-social button");
          await expect(buttons).toHaveCount(2);
          await expect(page.getByRole("button", { name: /Google/u })).toBeVisible();
          await expect(page.getByRole("button", { name: /Apple/u })).toBeVisible();
          await expect(
            page.locator("form[action*='/social/google'] input[name='authenticity_token']"),
          ).toHaveCount(1);
          await expect(
            page.locator("form[action*='/social/apple'] input[name='authenticity_token']"),
          ).toHaveCount(1);

          const [google, apple] = await buttons.evaluateAll((elements) =>
            elements.map((button) => {
              const mark = button.firstElementChild;
              const label = button.lastElementChild;
              const image = button.querySelector("picture img");

              if (
                !(mark instanceof HTMLElement) ||
                !(label instanceof HTMLElement) ||
                !(image instanceof HTMLImageElement)
              ) {
                throw new TypeError("Social button markup is missing its logo or label.");
              }

              const buttonBounds = button.getBoundingClientRect();
              const markBounds = mark.getBoundingClientRect();
              const labelBounds = label.getBoundingClientRect();
              const imageBounds = image.getBoundingClientRect();
              const buttonStyle = getComputedStyle(button);
              const labelStyle = getComputedStyle(label);

              return {
                width: buttonBounds.width,
                height: buttonBounds.height,
                borderRadius: buttonStyle.borderRadius,
                display: buttonStyle.display,
                alignItems: buttonStyle.alignItems,
                justifyContent: buttonStyle.justifyContent,
                fontSize: labelStyle.fontSize,
                fontWeight: labelStyle.fontWeight,
                gap: buttonStyle.columnGap,
                backgroundColor: buttonStyle.backgroundColor,
                color: buttonStyle.color,
                borderColor: buttonStyle.borderTopColor,
                groupCenterError: Math.abs(
                  (markBounds.left + labelBounds.right) / 2 -
                    (buttonBounds.left + buttonBounds.right) / 2,
                ),
                verticalCenterError: Math.abs(
                  (markBounds.top + markBounds.bottom) / 2 -
                    (labelBounds.top + labelBounds.bottom) / 2,
                ),
                imageSource: image.currentSrc,
                imageWidth: imageBounds.width,
                imageHeight: imageBounds.height,
              };
            }),
          );

          if (!google || !apple) {
            throw new Error("Expected Google and Apple buttons in the rendered page.");
          }

          expect(google.width).toBe(apple.width);
          expect(google.height).toBe(48);
          expect(apple.height).toBe(48);
          expect(google.borderRadius).toBe("24px");
          expect(apple.borderRadius).toBe("24px");
          expect(google.display).toBe("flex");
          expect(apple.display).toBe("flex");
          expect(google.alignItems).toBe("center");
          expect(apple.alignItems).toBe("center");
          expect(google.justifyContent).toBe("center");
          expect(apple.justifyContent).toBe("center");
          expect(google.fontSize).toBe("20px");
          expect(apple.fontSize).toBe("20px");
          expect(google.fontWeight).toBe("500");
          expect(apple.fontWeight).toBe("500");
          expect(google.gap).toBe("10px");
          expect(apple.gap).toBe("1.5px");
          expect(google.groupCenterError).toBeLessThan(1);
          expect(apple.groupCenterError).toBeLessThan(1);
          expect(google.verticalCenterError).toBeLessThan(1);
          expect(apple.verticalCenterError).toBeLessThan(1);
          expect(google.imageWidth).toBe(40);
          expect(google.imageHeight).toBe(40);
          expect(apple.imageHeight).toBe(48);
          expect(apple.imageWidth).toBeCloseTo((31 / 44) * 48, 1);

          const colors =
            colorScheme === "dark"
              ? {
                  googleBackground: "rgb(19, 19, 20)",
                  googleText: "rgb(227, 227, 227)",
                  googleBorder: "rgb(142, 145, 143)",
                  appleBackground: "rgb(255, 255, 255)",
                  appleText: "rgb(0, 0, 0)",
                  googleAsset: "google_g_dark.svg",
                  appleAsset: "apple_logo_black.svg",
                }
              : {
                  googleBackground: "rgb(255, 255, 255)",
                  googleText: "rgb(31, 31, 31)",
                  googleBorder: "rgb(116, 119, 117)",
                  appleBackground: "rgb(0, 0, 0)",
                  appleText: "rgb(255, 255, 255)",
                  googleAsset: "google_g_light.svg",
                  appleAsset: "apple_logo_white.svg",
                };

          expect(google.backgroundColor).toBe(colors.googleBackground);
          expect(google.color).toBe(colors.googleText);
          expect(google.borderColor).toBe(colors.googleBorder);
          expect(apple.backgroundColor).toBe(colors.appleBackground);
          expect(apple.color).toBe(colors.appleText);
          expect(google.imageSource).toContain(colors.googleAsset);
          expect(apple.imageSource).toContain(colors.appleAsset);

          const socialListGap = await page
            .locator(".auth-app-social")
            .evaluate((list) => getComputedStyle(list).rowGap);
          expect(socialListGap).toBe("12px");
          expect(
            await page.evaluate(() => document.documentElement.scrollWidth),
          ).toBeLessThanOrEqual(width);
        }
      }
    }
  },
);
