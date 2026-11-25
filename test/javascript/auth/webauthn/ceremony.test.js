import { describe, expect, it, vi } from "vitest";

import {
  authenticate,
  register,
} from "../../../../app/assets/javascripts/auth/webauthn/ceremony.js";

describe("WebAuthn credential ceremonies", () => {
  it("registers with parsed attestation options and returns the serialized credential", async () => {
    const options = {
      challenge: "AQID",
      rp: { id: "app.localhost", name: "Umaxica" },
      user: { id: "BAU", name: "user", displayName: "User" },
      pubKeyCredParams: [{ type: "public-key", alg: -7 }],
      authenticatorSelection: { userVerification: "required" },
      attestation: "none",
    };
    const credential = {
      rawId: new Uint8Array([1, 2]).buffer,
      type: "public-key",
      authenticatorAttachment: "platform",
      getClientExtensionResults: () => ({ credProps: { rk: true } }),
      response: {
        clientDataJSON: new Uint8Array([3]).buffer,
        attestationObject: new Uint8Array([4, 5]).buffer,
        getTransports: () => ["internal"],
      },
    };
    const { signal } = new AbortController();
    /** @type {CredentialCreationOptions} */
    let requestedOptions = {};
    const credentials = {
      create: vi.fn(
        /** @param {CredentialCreationOptions} creationOptions */
        async (creationOptions) => {
          requestedOptions = creationOptions;
          return credential;
        },
      ),
    };

    const result = await register(options, credentials, { signal });

    expect(credentials.create).toHaveBeenCalledTimes(1);
    expect(requestedOptions.publicKey.challenge).toEqual(new Uint8Array([1, 2, 3]));
    expect(requestedOptions.signal).toBe(signal);
    expect(result).toEqual({
      authenticatorAttachment: "platform",
      clientExtensionResults: { credProps: { rk: true } },
      id: "AQI",
      rawId: "AQI",
      response: { clientDataJSON: "Aw", attestationObject: "BAU", transports: ["internal"] },
      type: "public-key",
    });
  });

  it("authenticates with parsed assertion options and returns the serialized credential", async () => {
    const options = {
      challenge: "AQID",
      allowCredentials: [{ type: "public-key", id: "BAU" }],
      userVerification: "required",
    };
    const credential = {
      rawId: new Uint8Array([1, 2]).buffer,
      type: "public-key",
      response: {
        clientDataJSON: new Uint8Array([3]).buffer,
        authenticatorData: new Uint8Array([4, 5]).buffer,
        signature: new Uint8Array([6, 7]).buffer,
        userHandle: null,
      },
    };
    const { signal } = new AbortController();
    /** @type {CredentialRequestOptions} */
    let requestedOptions = {};
    const credentials = {
      get: vi.fn(
        /** @param {CredentialRequestOptions} requestOptions */
        async (requestOptions) => {
          requestedOptions = requestOptions;
          return credential;
        },
      ),
    };

    const result = await authenticate(options, credentials, { signal });

    expect(credentials.get).toHaveBeenCalledTimes(1);
    expect(requestedOptions.publicKey.challenge).toEqual(new Uint8Array([1, 2, 3]));
    expect(requestedOptions.publicKey.allowCredentials[0].id).toEqual(new Uint8Array([4, 5]));
    expect(requestedOptions.signal).toBe(signal);
    expect(result).toEqual({
      id: "AQI",
      rawId: "AQI",
      response: {
        clientDataJSON: "Aw",
        authenticatorData: "BAU",
        signature: "Bgc",
        userHandle: null,
      },
      type: "public-key",
    });
  });

  it("rejects malformed creation options before calling credentials.create", async () => {
    const credentials = { create: vi.fn() };
    const options = {
      challenge: "AQID",
      rp: { id: "app.localhost", name: "Umaxica" },
      user: { id: "BAU", name: "user", displayName: "User" },
      pubKeyCredParams: [{ type: "password", alg: -7 }],
    };

    await expect(register(options, credentials)).rejects.toThrow(TypeError);
    expect(credentials.create).not.toHaveBeenCalled();
  });

  it("rejects malformed assertion credential entries before calling credentials.get", async () => {
    const credentials = { get: vi.fn() };
    const options = { challenge: "AQID", allowCredentials: [{ type: "public-key", id: "*" }] };

    await expect(authenticate(options, credentials)).rejects.toThrow(TypeError);
    expect(credentials.get).not.toHaveBeenCalled();
  });

  it("rejects a credentials container without the ceremony method", async () => {
    await expect(register({ challenge: "AQID" }, {})).rejects.toThrow(TypeError);
    await expect(authenticate({ challenge: "AQID" }, {})).rejects.toThrow(TypeError);
  });

  it("rejects a null credential returned by the browser", async () => {
    const creationOptions = {
      challenge: "AQID",
      rp: { id: "app.localhost", name: "Umaxica" },
      user: { id: "BAU", name: "user", displayName: "User" },
      pubKeyCredParams: [{ type: "public-key", alg: -7 }],
    };
    const requestOptions = { challenge: "AQID" };

    await expect(register(creationOptions, { create: async () => null })).rejects.toThrow(
      TypeError,
    );
    await expect(authenticate(requestOptions, { get: async () => null })).rejects.toThrow(
      TypeError,
    );
  });
});
