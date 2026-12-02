import { expect, it, vi } from "vitest";

// Its own file: the guard registers window listeners on import, and a fresh environment keeps
// another test's guard from answering this page's restore.
const respond = () => Promise.resolve(new Response(null, { status: 410 }));

it("refuses a restored page on expired snapshot", async () => {
  document.body.innerHTML = `
    <script type="module" data-auth-ceremony-history-guard data-endpoint="/sign/in"
            data-snapshot="snap-2" data-refusal="Refused"></script>
    <main><form><button>Continue</button></form></main>
  `;
  const fetcher = vi.fn(respond);
  vi.stubGlobal("fetch", fetcher);
  try {
    await import("../../../app/assets/javascripts/auth/history_guard.js");
    const main = document.querySelector("main");
    if (!(main instanceof HTMLElement)) {
      throw new TypeError("Missing Auth main content");
    }

    window.dispatchEvent(new PageTransitionEvent("pageshow", { persisted: true }));
    await vi.waitFor(() => expect(main.textContent).toBe("Refused"));

    expect(main.getAttribute("role")).toBe("alert");
    expect(fetcher.mock.calls[0]?.[1]?.headers).toEqual({ "X-Cosmos-Ceremony-History": "snap-2" });
  } finally {
    vi.unstubAllGlobals();
  }
});
