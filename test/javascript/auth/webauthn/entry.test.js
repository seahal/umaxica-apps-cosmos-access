import { expect, it, vi } from "vitest";

it("binds the passkey ceremonies of the current document on load", async () => {
  const bindAuthPasskeyCeremonies = vi.fn();
  vi.doMock("../../../../app/assets/javascripts/auth/webauthn/binding.js", () => ({ bindAuthPasskeyCeremonies }));
  try {
    await import("../../../../app/assets/javascripts/auth/webauthn/entry.js");

    expect(bindAuthPasskeyCeremonies).toHaveBeenCalledWith(document);
  } finally {
    vi.doUnmock("../../../../app/assets/javascripts/auth/webauthn/binding.js");
  }
});
