import { randomBytes, randomUUID } from "node:crypto";

import { defineConfig, devices } from "playwright/test";

import { railsOrigin } from "./e2e/rails/settings";

const inheritedEnvironment = process.env["RAILS_ENV"];
if (inheritedEnvironment !== undefined && inheritedEnvironment !== "test") {
  throw new Error("Rails E2E refuses RAILS_ENV other than test");
}
// Playwright reloads this configuration in each worker. The parent provisions a
// fresh test scope and the worker inherits that same scope for Rails fixture setup.
const inWorker = process.env["TEST_WORKER_INDEX"] !== undefined;
const runId = inWorker ? process.env["VALKEY_NAMESPACE_RUN_ID"] : `rails-e2e-${randomUUID()}`;
const secretKeyBase = inWorker ? process.env["SECRET_KEY_BASE"] : randomBytes(64).toString("hex");
if (!runId || !secretKeyBase) {
  throw new Error("Rails E2E worker is missing its isolated server configuration");
}
const chromiumExecutablePath = process.env["PLAYWRIGHT_CHROMIUM_EXECUTABLE"];

// Share the isolated server credentials with browser-side fixture setup subprocesses.
process.env["RAILS_ENV"] = "test";
process.env["RACK_ENV"] = "test";
process.env["SECRET_KEY_BASE"] = secretKeyBase;
process.env["UMAXICA_RUNTIME_ROLE"] = "shared";
process.env["VALKEY_NAMESPACE_RUN_ID"] = runId;
process.env["VALKEY_NAMESPACE_WORKER_ID"] = "browser";

export default defineConfig({
  testDir: "./e2e/rails",
  fullyParallel: false,
  workers: 1,
  forbidOnly: true,
  retries: 0,
  reporter: [["list"]],
  outputDir: "tmp/e2e-rails/results",
  use: {
    baseURL: railsOrigin,
    headless: true,
    serviceWorkers: "block",
    screenshot: "only-on-failure",
    trace: "retain-on-failure",
  },
  projects: [
    {
      name: "rails-chromium",
      use: {
        ...devices["Desktop Chrome"],
        launchOptions: {
          args: [
            "--host-resolver-rules=MAP auth.app.localhost 127.0.0.1, MAP auth.org.localhost 127.0.0.1",
          ],
          ...(chromiumExecutablePath === undefined
            ? {}
            : {
                executablePath: chromiumExecutablePath,
                chromiumSandbox: true,
              }),
        },
      },
    },
  ],
  webServer: {
    command: "bundle exec ruby scripts/e2e/server.rb",
    wait: { stdout: /Rails E2E: ready/u },
    reuseExistingServer: false,
    timeout: 240_000,
    gracefulShutdown: { signal: "SIGTERM", timeout: 30_000 },
    stdout: "pipe",
    stderr: "pipe",
    env: {
      RAILS_ENV: "test",
      RACK_ENV: "test",
      RAILS_BROWSER_E2E: "1",
      UMAXICA_RUNTIME_ROLE: "shared",
      SECRET_KEY_BASE: secretKeyBase,
      VALKEY_NAMESPACE_RUN_ID: runId,
      VALKEY_NAMESPACE_WORKER_ID: "browser",
      PARALLEL_WORKERS: "1",
      WEBAUTHN_APP_RP_ID: "auth.app.localhost",
      WEBAUTHN_APP_ORIGIN: "http://auth.app.localhost:3198",
      WEBAUTHN_ORG_RP_ID: "auth.org.localhost",
      WEBAUTHN_ORG_ORIGIN: "http://auth.org.localhost:3198",
    },
  },
});
