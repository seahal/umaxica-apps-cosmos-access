import { defineConfig } from "vitest/config";

// Unit tests for browser modules served to Auth ceremony screens (for example WebAuthn).
export default defineConfig({
  test: {
    environment: "jsdom",
    include: ["test/javascript/**/*.test.js"],
    passWithNoTests: true,
    coverage: {
      provider: "v8",
      include: ["app/assets/javascripts/**/*.js"],
      reportsDirectory: "coverage/javascript",
      reporter: ["text", "html"],
      // A floor, not a target: raise it as tests land and never lower it to pass.
      thresholds: {
        statements: 83,
        branches: 76,
        functions: 95,
        lines: 83,
      },
    },
  },
});
