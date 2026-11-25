import { expect, it, vi } from "vitest";

it("conceals a restored Auth page without a live history snapshot", async () => {
  document.body.innerHTML = `
    <script type="module" data-auth-ceremony-history-guard
            data-endpoint="/sign/in" data-refusal="This action is not available"></script>
    <main><form><button>Continue</button></form></main>
  `;
  const fetcher = vi.fn();
  vi.stubGlobal("fetch", fetcher);
  try {
    await import("../../../app/assets/javascripts/auth/history_guard.js");
    const main = document.querySelector("main");
    if (!(main instanceof HTMLElement)) {
      throw new TypeError("Missing Auth main content");
    }
    expect(main.hidden).toBe(false);
    expect(main.querySelector("form")).not.toBeNull();

    window.dispatchEvent(new PageTransitionEvent("pagehide", { persisted: true }));
    expect(main.hidden).toBe(true);
    expect(main.inert).toBe(true);

    window.dispatchEvent(new PageTransitionEvent("pageshow", { persisted: true }));
    await vi.waitFor(() => expect(main.textContent).toBe("This action is not available"));
    expect(main.getAttribute("role")).toBe("alert");
    expect(main.hidden).toBe(false);
    expect(main.querySelector("form")).toBeNull();
    expect(fetcher).not.toHaveBeenCalled();
  } finally {
    vi.unstubAllGlobals();
  }
});
