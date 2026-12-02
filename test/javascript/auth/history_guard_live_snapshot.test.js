import { expect, it, vi } from "vitest";

// Its own file: the guard registers window listeners on import, and a fresh environment keeps
// another test's guard from answering this page's restore.
it("keeps a restored page whose live snapshot the server still accepts", async () => {
  document.body.innerHTML = `
    <script type="module" data-auth-ceremony-history-guard data-endpoint="https://auth.example/sign/in?x=1"
            data-snapshot="snap-1" data-reference="ref-1" data-refusal="Refused"></script>
    <main><form><button>Continue</button></form></main>
  `;
  const fetcher = vi.fn().mockResolvedValue(new Response(null, { status: 204 }));
  vi.stubGlobal("fetch", fetcher);
  try {
    await import("../../../app/assets/javascripts/auth/history_guard.js");
    const main = document.querySelector("main");
    if (!(main instanceof HTMLElement)) {
      throw new TypeError("Missing Auth main content");
    }

    window.dispatchEvent(new PageTransitionEvent("pageshow", { persisted: true }));
    await vi.waitFor(() => expect(main.hidden).toBe(false));

    expect(main.inert).toBe(false);
    expect(main.querySelector("form")).not.toBeNull();
    expect(fetcher).toHaveBeenCalledWith("/sign/in", {
      method: "HEAD",
      credentials: "same-origin",
      cache: "no-store",
      redirect: "error",
      headers: { "X-Cosmos-Ceremony-History": "snap-1", "X-Cosmos-Ceremony-Reference": "ref-1" },
    });
  } finally {
    vi.unstubAllGlobals();
  }
});
