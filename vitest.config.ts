import { defineConfig } from "vitest/config";

// Unit tests for browser modules served to Auth ceremony screens (for example WebAuthn).
export default defineConfig({
  test: {
    environment: "jsdom",
    include: ["test/javascript/**/*.test.js"],
    passWithNoTests: true,
  },
});
