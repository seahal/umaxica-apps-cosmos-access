import { describe, expect, it, vi } from "vitest";

import {
  PasskeyProtocolError,
  deliverResult,
  fetchOptions,
} from "../../../../app/assets/javascripts/auth/webauthn/transport.js";

describe("WebAuthn transport", () => {
  it("posts options with the Rails CSRF header, same-origin credentials and the caller body", async () => {
    const body = new URLSearchParams({ identifier_type: "email", email: "person@example.test" });
    const { signal } = new AbortController();
    let requestedUrl = "";
    /** @type {RequestInit} */
    let requestedOptions = {};
    const fetcher = vi.fn(
      /** @param {RequestInfo | URL} url @param {RequestInit} [options] */
      async (url, options = {}) => {
        requestedUrl = typeof url === "string" ? url : url instanceof URL ? url.href : url.url;
        requestedOptions = options;
        return {
          ok: true,
          status: 200,
          json: async () => ({ challenge_id: "challenge-1", options: { challenge: "AQID" } }),
        };
      },
    );

    const result = await fetchOptions({
      url: "/sign/in/passkey/options",
      csrfToken: "page-token",
      body,
      signal,
      fetcher,
    });

    expect(requestedUrl).toBe(new URL("/sign/in/passkey/options", globalThis.location.href).href);
    expect(requestedOptions.method).toBe("POST");
    expect(requestedOptions.headers).toEqual({
      Accept: "application/json",
      "X-CSRF-Token": "page-token",
    });
    expect(requestedOptions.credentials).toBe("same-origin");
    expect(requestedOptions.redirect).toBe("error");
    expect(requestedOptions.body).toBe(body);
    expect(requestedOptions.signal).toBe(signal);
    expect(result).toEqual({ challengeId: "challenge-1", options: { challenge: "AQID" } });
  });

  it("rejects options requests without the page authenticity token", async () => {
    const fetcher = vi.fn();

    await expect(fetchOptions({ url: "/options", csrfToken: "", fetcher })).rejects.toThrow(
      TypeError,
    );
    expect(fetcher).not.toHaveBeenCalled();
  });

  it("carries the signed Auth App flow binding from the options response", async () => {
    const result = await fetchOptions({
      url: "/sign/in/passkey/options",
      csrfToken: "page-token",
      fetcher: async () => ({
        ok: true,
        status: 200,
        headers: new Headers({ "X-Auth-Flow-Binding": "signed-page-context" }),
        json: async () => ({ challenge_id: "challenge-1", options: { challenge: "AQID" } }),
      }),
    });

    expect(result.flowBinding).toBe("signed-page-context");
  });

  it("rejects options requests to a different origin before fetching", async () => {
    const fetcher = vi.fn();

    await expect(
      fetchOptions({
        url: "https://elsewhere.example/options",
        csrfToken: "page-token",
        fetcher,
      }),
    ).rejects.toThrow(TypeError);
    expect(fetcher).not.toHaveBeenCalled();
  });

  it("reports an ended ceremony from HTTP 410", async () => {
    await expect(
      fetchOptions({
        url: "/options",
        csrfToken: "page-token",
        fetcher: async () => ({ ok: false, status: 410, json: async () => ({}) }),
      }),
    ).rejects.toMatchObject({ name: "PasskeyTransportError", status: 410, serverMessage: null });
  });

  it("preserves the localized server message from HTTP 422", async () => {
    await expect(
      fetchOptions({
        url: "/options",
        csrfToken: "page-token",
        fetcher: async () => ({
          ok: false,
          status: 422,
          json: async () => ({ error: "Enter an identifier" }),
        }),
      }),
    ).rejects.toMatchObject({
      name: "PasskeyTransportError",
      status: 422,
      serverMessage: "Enter an identifier",
    });
  });

  it("preserves the plain-text identifier error from Rails", async () => {
    await expect(
      fetchOptions({
        url: "/options",
        csrfToken: "page-token",
        fetcher: async () =>
          new Response("Enter an email address or telephone number.", {
            status: 422,
            headers: { "Content-Type": "text/plain; charset=utf-8" },
          }),
      }),
    ).rejects.toMatchObject({
      status: 422,
      serverMessage: "Enter an email address or telephone number.",
    });
  });

  it("rejects malformed successful options responses", async () => {
    await expect(
      fetchOptions({
        url: "/options",
        csrfToken: "page-token",
        fetcher: async () => ({
          ok: true,
          status: 200,
          json: async () => ({ challenge_id: "", options: [] }),
        }),
      }),
    ).rejects.toBeInstanceOf(PasskeyProtocolError);
  });

  it("fills hidden form fields and enables the normal submit button without fetching", async () => {
    document.body.innerHTML = `
      <form action="/sign/in/passkey/verification" method="post">
        <input type="hidden" name="authenticity_token" value="page-token">
        <input type="hidden" name="challenge_id" value="">
        <input type="hidden" name="assertion_json" value="">
        <button type="submit" data-webauthn-result disabled>Continue</button>
      </form>
    `;
    const form = document.querySelector("form");
    const submitButton = form.querySelector("[data-webauthn-result]");
    const fetcher = vi.fn();

    const result = await deliverResult({
      mode: "form",
      form,
      challengeId: "challenge-1",
      credential: {
        type: "public-key",
        response: {
          authenticatorData: "AQID",
          clientDataJSON: "BAU",
          signature: "Bgc",
          userHandle: null,
        },
      },
      submitButton,
      fetcher,
    });

    expect(form.elements.namedItem("challenge_id").value).toBe("challenge-1");
    const assertionJsonField = form.elements.namedItem("assertion_json");
    if (!(assertionJsonField instanceof HTMLInputElement)) {
      throw new TypeError("assertion result field must be an input");
    }
    expect(JSON.parse(assertionJsonField.value)).toEqual({
      type: "public-key",
      response: {
        authenticatorData: "AQID",
        clientDataJSON: "BAU",
        signature: "Bgc",
        userHandle: null,
      },
    });
    expect(submitButton.disabled).toBe(false);
    expect(fetcher).not.toHaveBeenCalled();
    expect(result).toEqual({ form, mode: "form" });
  });

  it("posts the future fetch delivery mode with CSRF and follows a same-origin returned location", async () => {
    document.body.innerHTML = `
      <form action="/settings/passkeys" method="post">
        <input type="hidden" name="authenticity_token" value="page-token">
        <input type="hidden" name="challenge_id" value="">
        <input type="hidden" name="attestation_json" value="">
      </form>
    `;
    const form = document.querySelector("form");
    /** @type {RequestInit} */
    let requestedOptions = {};
    const fetcher = vi.fn(
      /** @param {RequestInfo | URL} _url @param {RequestInit} [options] */
      async (_url, options = {}) => {
        requestedOptions = options;
        return {
          ok: true,
          status: 200,
          json: async () => ({ location: "/identity/passkey-enrollment/completion" }),
        };
      },
    );
    const navigate = vi.fn();

    const result = await deliverResult({
      mode: "fetch",
      form,
      challengeId: "challenge-1",
      credential: {
        type: "public-key",
        response: { attestationObject: "AQID", clientDataJSON: "BAU", transports: [] },
      },
      csrfToken: "page-token",
      fetcher,
      navigate,
    });

    expect(requestedOptions.method).toBe("POST");
    expect(requestedOptions.headers).toEqual({
      Accept: "application/json",
      "X-CSRF-Token": "page-token",
    });
    expect(requestedOptions.credentials).toBe("same-origin");
    expect(requestedOptions.redirect).toBe("error");
    if (!(requestedOptions.body instanceof URLSearchParams)) {
      throw new TypeError("fetch delivery body must be URL encoded");
    }
    expect(requestedOptions.body.get("challenge_id")).toBe("challenge-1");
    expect(navigate).toHaveBeenCalledWith(
      new URL("/identity/passkey-enrollment/completion", globalThis.location.href).href,
    );
    expect(result.mode).toBe("fetch");
  });

  it("refuses a cross-origin location from the future fetch delivery response", async () => {
    document.body.innerHTML = `
      <form action="/settings/passkeys" method="post">
        <input type="hidden" name="authenticity_token" value="page-token">
        <input type="hidden" name="challenge_id" value="">
        <input type="hidden" name="attestation_json" value="">
      </form>
    `;
    const form = document.querySelector("form");
    const navigate = vi.fn();

    await expect(
      deliverResult({
        mode: "fetch",
        form,
        challengeId: "challenge-1",
        credential: {
          type: "public-key",
          response: { attestationObject: "AQID", clientDataJSON: "BAU", transports: [] },
        },
        csrfToken: "page-token",
        fetcher: async () => ({
          ok: true,
          status: 200,
          json: async () => ({ location: "https://elsewhere.example/" }),
        }),
        navigate,
      }),
    ).rejects.toThrow(TypeError);
    expect(navigate).not.toHaveBeenCalled();
  });
});
