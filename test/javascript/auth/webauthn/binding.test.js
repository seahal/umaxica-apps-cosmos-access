import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import { bindAuthPasskeyCeremonies } from "../../../../app/assets/javascripts/auth/webauthn/binding.js";

beforeEach(() => {
  document.body.innerHTML = "";
  vi.stubGlobal("PublicKeyCredential", undefined);
});

afterEach(() => {
  vi.unstubAllGlobals();
});

describe("Auth WebAuthn binding", () => {
  it("shows the unsupported message without starting a ceremony when WebAuthn is unavailable", () => {
    document.body.innerHTML = `
      <div data-webauthn-mode="assertion" data-webauthn-options-url="/options"
           data-webauthn-message-checking="Checking" data-webauthn-message-verified="Verified"
           data-webauthn-message-failed="Failed" data-webauthn-message-cancelled="Cancelled"
           data-webauthn-message-already-registered="Already registered" data-webauthn-message-unsupported="Unsupported"
           data-webauthn-message-ended="Ended" data-webauthn-message-input-error="Input error">
        <button type="button" data-webauthn-begin>Begin</button>
        <p data-webauthn-status></p>
        <form data-webauthn-submit="form">
          <input type="hidden" name="authenticity_token" value="page-token">
          <input type="hidden" name="challenge_id" value="">
          <input type="hidden" name="assertion_json" value="">
          <button type="submit" data-webauthn-result disabled>Continue</button>
        </form>
      </div>
    `;
    const beginButton = document.querySelector("button");
    const fetcher = vi.fn();
    const credentials = { get: vi.fn() };

    bindAuthPasskeyCeremonies(document, { credentials, fetcher, publicKeyCredential: null });
    beginButton.click();

    expect(document.querySelector("[data-webauthn-status]").textContent).toBe("Unsupported");
    expect(beginButton.disabled).toBe(false);
    expect(fetcher).not.toHaveBeenCalled();
    expect(credentials.get).not.toHaveBeenCalled();
  });

  it("maps user cancellation to the view message and leaves the begin control available", async () => {
    document.body.innerHTML = `
      <div data-webauthn-mode="assertion" data-webauthn-options-url="/options"
           data-webauthn-message-checking="Checking" data-webauthn-message-verified="Verified"
           data-webauthn-message-failed="Failed" data-webauthn-message-cancelled="Cancelled"
           data-webauthn-message-already-registered="Already registered" data-webauthn-message-unsupported="Unsupported"
           data-webauthn-message-ended="Ended" data-webauthn-message-input-error="Input error">
        <button type="button" data-webauthn-begin>Begin</button>
        <p data-webauthn-status></p>
        <form action="/verification/passkey" method="post" data-webauthn-submit="auto-form">
          <input type="hidden" name="authenticity_token" value="page-token">
          <input type="hidden" name="challenge_id" value="">
          <input type="hidden" name="assertion_json" value="">
        </form>
      </div>
    `;
    const fetcher = vi.fn(async () => ({
      ok: true,
      status: 200,
      json: async () => ({ challenge_id: "challenge-1", options: { challenge: "AQID" } }),
    }));
    const credentials = {
      get: vi.fn(async () => {
        throw Object.assign(new Error("cancelled"), { name: "NotAllowedError" });
      }),
    };
    const dispose = bindAuthPasskeyCeremonies(document, {
      credentials,
      fetcher,
      publicKeyCredential: {},
    });

    const submit = vi.fn(/** @param {Event} event */ (event) => event.preventDefault());
    document.querySelector("form").addEventListener("submit", submit);
    document.querySelector("button").click();
    await vi.waitFor(() =>
      expect(document.querySelector("[data-webauthn-status]").textContent).toBe("Cancelled"),
    );

    expect(credentials.get).toHaveBeenCalledTimes(1);
    expect(document.querySelector("[data-webauthn-begin]").disabled).toBe(false);
    expect(submit).not.toHaveBeenCalled();
    dispose();
  });

  it("aborts pending options on each page hide after a history restore", async () => {
    document.body.innerHTML = `
      <div data-webauthn-mode="assertion" data-webauthn-options-url="/options"
           data-webauthn-message-checking="Checking" data-webauthn-message-verified="Verified"
           data-webauthn-message-failed="Failed" data-webauthn-message-cancelled="Cancelled"
           data-webauthn-message-already-registered="Already registered" data-webauthn-message-unsupported="Unsupported"
           data-webauthn-message-ended="Ended" data-webauthn-message-input-error="Input error">
        <button type="button" data-webauthn-begin>Begin</button>
        <p data-webauthn-status></p>
        <form data-webauthn-submit="form">
          <input type="hidden" name="authenticity_token" value="page-token">
          <input type="hidden" name="challenge_id" value="">
          <input type="hidden" name="assertion_json" value="">
          <button type="submit" data-webauthn-result disabled>Continue</button>
        </form>
      </div>
    `;
    /** @type {AbortSignal[]} */
    const signals = [];
    const credentials = { get: vi.fn() };
    const dispose = bindAuthPasskeyCeremonies(document, {
      credentials,
      publicKeyCredential: {},
      fetcher: async (_input, init) => {
        const signal = init?.signal;
        if (!signal) {
          throw new Error("Options request has no abort signal");
        }
        signals.push(signal);
        return new Promise((_resolve, reject) => {
          signal.addEventListener("abort", () => reject(signal.reason), { once: true });
        });
      },
    });

    try {
      const begin = document.querySelector("[data-webauthn-begin]");
      if (!(begin instanceof HTMLButtonElement)) {
        throw new TypeError("Missing begin button");
      }
      for (const count of [1, 2]) {
        begin.click();
        await vi.waitFor(() => expect(signals).toHaveLength(count));
        globalThis.dispatchEvent(new Event("pagehide"));
        await vi.waitFor(() => expect(begin.disabled).toBe(false));
      }

      expect(signals.every((signal) => signal.aborted)).toBe(true);
      expect(credentials.get).not.toHaveBeenCalled();
      expect(document.querySelector("[data-webauthn-status]").textContent).toBe("Cancelled");
    } finally {
      dispose();
    }
  });

  it("maps InvalidStateError to the already-registered view message", async () => {
    document.body.innerHTML = `
      <div data-webauthn-mode="attestation" data-webauthn-options-url="/options"
           data-webauthn-message-checking="Checking" data-webauthn-message-verified="Verified"
           data-webauthn-message-failed="Failed" data-webauthn-message-cancelled="Cancelled"
           data-webauthn-message-already-registered="Already registered" data-webauthn-message-unsupported="Unsupported"
           data-webauthn-message-ended="Ended" data-webauthn-message-input-error="Input error">
        <button type="button" data-webauthn-begin>Begin</button>
        <p data-webauthn-status></p>
        <form data-webauthn-submit="form">
          <input type="hidden" name="authenticity_token" value="page-token">
          <input type="hidden" name="challenge_id" value="">
          <input type="hidden" name="attestation_json" value="">
          <button type="submit" data-webauthn-result disabled>Continue</button>
        </form>
      </div>
    `;
    const fetcher = vi.fn(async () => ({
      ok: true,
      status: 200,
      json: async () => ({
        challenge_id: "challenge-1",
        options: {
          challenge: "AQID",
          rp: { id: "app.localhost", name: "Umaxica" },
          user: { id: "BAU", name: "user", displayName: "User" },
          pubKeyCredParams: [{ type: "public-key", alg: -7 }],
        },
      }),
    }));
    const credentials = {
      create: vi.fn(async () => {
        throw Object.assign(new Error("already registered"), { name: "InvalidStateError" });
      }),
    };
    const dispose = bindAuthPasskeyCeremonies(document, {
      credentials,
      fetcher,
      publicKeyCredential: {},
    });

    document.querySelector("button").click();
    await vi.waitFor(() =>
      expect(document.querySelector("[data-webauthn-status]").textContent).toBe(
        "Already registered",
      ),
    );

    expect(credentials.create).toHaveBeenCalledTimes(1);
    expect(document.querySelector("[data-webauthn-begin]").disabled).toBe(false);
    dispose();
  });

  it("maps HTTP 410 to the ended message and disables the begin control", async () => {
    document.body.innerHTML = `
      <div data-webauthn-mode="assertion" data-webauthn-options-url="/options"
           data-webauthn-message-checking="Checking" data-webauthn-message-verified="Verified"
           data-webauthn-message-failed="Failed" data-webauthn-message-cancelled="Cancelled"
           data-webauthn-message-already-registered="Already registered" data-webauthn-message-unsupported="Unsupported"
           data-webauthn-message-ended="Ended" data-webauthn-message-input-error="Input error">
        <button type="button" data-webauthn-begin>Begin</button>
        <p data-webauthn-status></p>
        <form action="/verification/passkey" method="post" data-webauthn-submit="auto-form">
          <input type="hidden" name="authenticity_token" value="page-token">
          <input type="hidden" name="challenge_id" value="">
          <input type="hidden" name="assertion_json" value="">
        </form>
      </div>
    `;
    const fetcher = vi.fn(async () => ({ ok: false, status: 410, json: async () => ({}) }));
    const credentials = { get: vi.fn() };
    const dispose = bindAuthPasskeyCeremonies(document, {
      credentials,
      fetcher,
      publicKeyCredential: {},
    });

    const submit = vi.fn(/** @param {Event} event */ (event) => event.preventDefault());
    document.querySelector("form").addEventListener("submit", submit);
    document.querySelector("button").click();
    await vi.waitFor(() =>
      expect(document.querySelector("[data-webauthn-status]").textContent).toBe("Ended"),
    );

    expect(document.querySelector("[data-webauthn-begin]").disabled).toBe(true);
    expect(credentials.get).not.toHaveBeenCalled();
    expect(submit).not.toHaveBeenCalled();
    dispose();
  });

  it("shows the server message for HTTP 422 and leaves the begin control available", async () => {
    document.body.innerHTML = `
      <div data-webauthn-mode="assertion" data-webauthn-options-url="/options"
           data-webauthn-message-checking="Checking" data-webauthn-message-verified="Verified"
           data-webauthn-message-failed="Failed" data-webauthn-message-cancelled="Cancelled"
           data-webauthn-message-already-registered="Already registered" data-webauthn-message-unsupported="Unsupported"
           data-webauthn-message-ended="Ended" data-webauthn-message-input-error="Input error">
        <button type="button" data-webauthn-begin>Begin</button>
        <p data-webauthn-status></p>
        <form action="/verification/passkey" method="post" data-webauthn-submit="auto-form">
          <input type="hidden" name="authenticity_token" value="page-token">
          <input type="hidden" name="challenge_id" value="">
          <input type="hidden" name="assertion_json" value="">
        </form>
      </div>
    `;
    const fetcher = vi.fn(async () => ({
      ok: false,
      status: 422,
      json: async () => ({ error: "Enter an identifier" }),
    }));
    const credentials = { get: vi.fn() };
    const dispose = bindAuthPasskeyCeremonies(document, {
      credentials,
      fetcher,
      publicKeyCredential: {},
    });

    const submit = vi.fn(/** @param {Event} event */ (event) => event.preventDefault());
    document.querySelector("form").addEventListener("submit", submit);
    document.querySelector("button").click();
    await vi.waitFor(() =>
      expect(document.querySelector("[data-webauthn-status]").textContent).toBe(
        "Enter an identifier",
      ),
    );

    expect(document.querySelector("[data-webauthn-begin]").disabled).toBe(false);
    expect(credentials.get).not.toHaveBeenCalled();
    expect(submit).not.toHaveBeenCalled();
    dispose();
  });

  it("uses the fixed identifier fields in the options POST", async () => {
    document.body.innerHTML = `
      <div data-webauthn-mode="assertion" data-webauthn-options-url="/options"
           data-webauthn-message-checking="Checking" data-webauthn-message-verified="Verified"
           data-webauthn-message-failed="Failed" data-webauthn-message-cancelled="Cancelled"
           data-webauthn-message-already-registered="Already registered" data-webauthn-message-unsupported="Unsupported"
           data-webauthn-message-ended="Ended" data-webauthn-message-input-error="Input error">
        <input type="radio" name="identifier_type" value="email" checked>
        <input type="email" name="email" value="person@example.test">
        <button type="button" data-webauthn-begin>Begin</button>
        <p data-webauthn-status></p>
        <form data-webauthn-submit="form">
          <input type="hidden" name="authenticity_token" value="page-token">
          <input type="hidden" name="challenge_id" value="">
          <input type="hidden" name="assertion_json" value="">
          <button type="submit" data-webauthn-result disabled>Continue</button>
        </form>
      </div>
    `;
    /** @type {BodyInit | null | undefined} */
    let requestBody;
    const fetcher = vi.fn(
      /** @param {RequestInfo | URL} _url @param {RequestInit} [options] */
      async (_url, options = {}) => {
        requestBody = options.body;
        return { ok: false, status: 422, json: async () => ({ error: "Enter an identifier" }) };
      },
    );
    const dispose = bindAuthPasskeyCeremonies(document, {
      credentials: { get: vi.fn() },
      fetcher,
      publicKeyCredential: {},
    });

    document.querySelector("button").click();
    await vi.waitFor(() =>
      expect(document.querySelector("[data-webauthn-status]").textContent).toBe(
        "Enter an identifier",
      ),
    );

    if (!(requestBody instanceof URLSearchParams)) {
      throw new TypeError("options request body must be URL encoded");
    }
    expect(requestBody.toString()).toBe("identifier_type=email&email=person%40example.test");
    dispose();
  });

  it("sends the stealth Turnstile token with the options POST and resets the widget", async () => {
    document.body.innerHTML = `
      <div data-webauthn-mode="assertion" data-webauthn-options-url="/options"
           data-webauthn-message-checking="Checking" data-webauthn-message-verified="Verified"
           data-webauthn-message-failed="Failed" data-webauthn-message-cancelled="Cancelled"
           data-webauthn-message-already-registered="Already registered" data-webauthn-message-unsupported="Unsupported"
           data-webauthn-message-ended="Ended" data-webauthn-message-input-error="Input error">
        <input type="radio" name="identifier_type" value="email" checked>
        <input type="email" name="email" value="person@example.test">
        <div data-webauthn-turnstile><input type="hidden" name="cf-turnstile-response" value="fixture-token"></div>
        <button type="button" data-webauthn-begin>Begin</button>
        <p data-webauthn-status></p>
        <form data-webauthn-submit="form">
          <input type="hidden" name="authenticity_token" value="page-token">
          <input type="hidden" name="challenge_id" value="">
          <input type="hidden" name="assertion_json" value="">
          <button type="submit" data-webauthn-result disabled>Continue</button>
        </form>
      </div>
    `;
    const reset = vi.fn();
    vi.stubGlobal("turnstile", { reset });
    /** @type {BodyInit | null | undefined} */
    let requestBody;
    const fetcher = vi.fn(
      /** @param {RequestInfo | URL} _url @param {RequestInit} [options] */
      async (_url, options = {}) => {
        requestBody = options.body;
        return { ok: false, status: 422, json: async () => ({ error: "Verification failed" }) };
      },
    );
    const dispose = bindAuthPasskeyCeremonies(document, {
      credentials: { get: vi.fn() },
      fetcher,
      publicKeyCredential: {},
    });

    document.querySelector("button").click();
    await vi.waitFor(() =>
      expect(document.querySelector("[data-webauthn-status]").textContent).toBe(
        "Verification failed",
      ),
    );

    if (!(requestBody instanceof URLSearchParams)) {
      throw new TypeError("options request body must be URL encoded");
    }
    expect(requestBody.get("cf-turnstile-response")).toBe("fixture-token");
    expect(reset).toHaveBeenCalledWith(document.querySelector("[data-webauthn-turnstile]"));
    dispose();
  });

  it("automatically posts the approved App step-up assertion exactly once", async () => {
    document.body.innerHTML = `
      <div data-webauthn-mode="assertion" data-webauthn-options-url="/options"
           data-webauthn-message-checking="Checking" data-webauthn-message-verified="Verified"
           data-webauthn-message-failed="Failed" data-webauthn-message-cancelled="Cancelled"
           data-webauthn-message-already-registered="Already registered" data-webauthn-message-unsupported="Unsupported"
           data-webauthn-message-ended="Ended" data-webauthn-message-input-error="Input error">
        <button type="button" data-webauthn-begin>Begin</button>
        <p data-webauthn-status></p>
        <form action="/verification/passkey" method="post" data-webauthn-submit="auto-form">
          <input type="hidden" name="authenticity_token" value="page-token">
          <input type="hidden" name="challenge_id" value="">
          <input type="hidden" name="assertion_json" value="">
        </form>
      </div>
    `;
    let finishCredential;
    const pendingCredential = new Promise((resolve) => {
      finishCredential = resolve;
    });
    const credentials = { get: vi.fn(() => pendingCredential) };
    const fetcher = vi.fn(async () => ({
      ok: true,
      status: 200,
      json: async () => ({ challenge_id: "challenge-1", options: { challenge: "AQID" } }),
    }));
    const dispose = bindAuthPasskeyCeremonies(document, {
      credentials,
      fetcher,
      publicKeyCredential: {},
    });
    const beginButton = document.querySelector("button");
    const form = document.querySelector("form");
    /** @type {FormData[]} */
    const submissions = [];
    form.addEventListener("submit", (event) => {
      event.preventDefault();
      submissions.push(new FormData(form));
    });

    beginButton.dispatchEvent(new MouseEvent("click", { bubbles: true }));
    await vi.waitFor(() => expect(credentials.get).toHaveBeenCalledTimes(1));
    beginButton.dispatchEvent(new MouseEvent("click", { bubbles: true }));
    expect(credentials.get).toHaveBeenCalledTimes(1);
    expect(submissions).toHaveLength(0);

    finishCredential({
      rawId: new Uint8Array([1, 2]).buffer,
      type: "public-key",
      response: {
        clientDataJSON: new Uint8Array([3]).buffer,
        authenticatorData: new Uint8Array([4]).buffer,
        signature: new Uint8Array([5]).buffer,
        userHandle: null,
      },
    });
    await vi.waitFor(() => expect(submissions).toHaveLength(1));

    expect(credentials.get).toHaveBeenCalledTimes(1);
    expect(fetcher).toHaveBeenCalledTimes(1);
    expect(document.querySelector("[data-webauthn-status]").textContent).toBe("Checking");
    expect(submissions[0].get("authenticity_token")).toBe("page-token");
    expect(submissions[0].get("challenge_id")).toBe("challenge-1");
    expect(submissions[0].get("assertion_json")).toEqual(expect.stringContaining('"rawId":"AQI"'));
    dispose();
  });
});
