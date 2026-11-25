import { afterEach, describe, expect, it, vi } from "vitest";

import {
  decodeBase64Url,
  encodeBase64Url,
  parseCreationOptions,
  parseRequestOptions,
  serializeCredential,
} from "../../../../app/assets/javascripts/auth/webauthn/codec.js";

afterEach(() => {
  vi.unstubAllGlobals();
});

describe("base64url codec", () => {
  it.each([
    ["zero required padding characters", "AQID", [1, 2, 3]],
    ["one required padding character", "AQI", [1, 2]],
    ["two required padding characters", "AQ", [1]],
  ])("decodes input needing %s", (_description, input, expected) => {
    expect([...decodeBase64Url(input)]).toEqual(expected);
  });

  it("rejects a one-character input whose padding calculation would require three characters", () => {
    expect(() => decodeBase64Url("A")).toThrow(TypeError);
  });

  it("decodes the empty base64url value to an empty byte sequence", () => {
    expect(decodeBase64Url("")).toEqual(new Uint8Array());
  });

  it("encodes bytes without base64 padding and accepts an ArrayBuffer view", () => {
    const bytes = new Uint8Array([0, 1, 2, 3, 4]);
    expect(encodeBase64Url(bytes.subarray(1, 4))).toBe("AQID");
    expect(encodeBase64Url(new Uint8Array().buffer)).toBe("");
  });

  it("rejects non-base64url characters and non-zero trailing pad bits", () => {
    expect(() => decodeBase64Url("AQ==")).toThrow(TypeError);
    expect(() => decodeBase64Url("AB")).toThrow(TypeError);
  });
});

describe("creation options codec", () => {
  it("parses valid JSON options and converts challenge, user id and excluded credential ids", () => {
    vi.stubGlobal("PublicKeyCredential", undefined);
    const parsed = parseCreationOptions({
      challenge: "AQID",
      rp: { id: "app.localhost", name: "Umaxica" },
      user: { id: "BAU", name: "user", displayName: "User" },
      pubKeyCredParams: [{ type: "public-key", alg: -7 }],
      timeout: 60_000,
      excludeCredentials: [{ type: "public-key", id: "Bg", transports: ["internal"] }],
      authenticatorSelection: { userVerification: "required" },
      attestation: "none",
    });

    expect([...parsed.challenge]).toEqual([1, 2, 3]);
    expect([...parsed.user.id]).toEqual([4, 5]);
    expect([...parsed.excludeCredentials[0].id]).toEqual([6]);
    expect(parsed.authenticatorSelection.userVerification).toBe("required");
  });

  it("rejects a missing challenge before calling the browser parser", () => {
    const options = {
      rp: { id: "app.localhost", name: "Umaxica" },
      user: { id: "BAU", name: "user", displayName: "User" },
      pubKeyCredParams: [{ type: "public-key", alg: -7 }],
    };
    expect(() => parseCreationOptions(options)).toThrow(TypeError);
  });

  it("rejects an empty creation challenge", () => {
    expect(() =>
      parseCreationOptions({
        challenge: "",
        rp: { id: "app.localhost", name: "Umaxica" },
        user: { id: "BAU", name: "user", displayName: "User" },
        pubKeyCredParams: [{ type: "public-key", alg: -7 }],
      }),
    ).toThrow(TypeError);
  });

  it.each([
    ["empty parameters", []],
    ["null parameters", null],
    ["wrong credential type", [{ type: "password", alg: -7 }]],
    ["non-integer algorithm", [{ type: "public-key", alg: "-7" }]],
    ["null entry", [null]],
  ])("rejects %s in pubKeyCredParams", (_description, pubKeyCredParams) => {
    expect(() =>
      parseCreationOptions({
        challenge: "AQID",
        rp: { id: "app.localhost", name: "Umaxica" },
        user: { id: "BAU", name: "user", displayName: "User" },
        pubKeyCredParams,
      }),
    ).toThrow(TypeError);
  });

  it.each([
    ["non-array excludeCredentials", "bad"],
    ["null descriptor", [null]],
    ["wrong descriptor type", [{ type: "password", id: "AQ" }]],
    ["empty descriptor id", [{ type: "public-key", id: "" }]],
    ["invalid descriptor id", [{ type: "public-key", id: "*" }]],
    ["non-string transport", [{ type: "public-key", id: "AQ", transports: [42] }]],
  ])("rejects %s", (_description, excludeCredentials) => {
    expect(() =>
      parseCreationOptions({
        challenge: "AQID",
        rp: { id: "app.localhost", name: "Umaxica" },
        user: { id: "BAU", name: "user", displayName: "User" },
        pubKeyCredParams: [{ type: "public-key", alg: -7 }],
        excludeCredentials,
      }),
    ).toThrow(TypeError);
  });

  it("accepts absent optional fields", () => {
    vi.stubGlobal("PublicKeyCredential", undefined);
    const parsed = parseCreationOptions({
      challenge: "AQID",
      rp: { id: "app.localhost", name: "Umaxica" },
      user: { id: "BAU", name: "user", displayName: "User" },
      pubKeyCredParams: [{ type: "public-key", alg: -7 }],
    });

    expect(parsed).not.toHaveProperty("timeout");
    expect(parsed).not.toHaveProperty("excludeCredentials");
    expect(parsed).not.toHaveProperty("authenticatorSelection");
    expect(parsed).not.toHaveProperty("extensions");
  });

  it("omits null optional fields before using the browser parser", () => {
    vi.stubGlobal("PublicKeyCredential", undefined);
    const parsed = parseCreationOptions({
      challenge: "AQID",
      rp: { id: "app.localhost", name: "Umaxica" },
      user: { id: "BAU", name: "user", displayName: "User" },
      pubKeyCredParams: [{ type: "public-key", alg: -7 }],
      timeout: null,
      excludeCredentials: null,
      authenticatorSelection: null,
      attestation: null,
      attestationFormats: null,
      extensions: null,
      hints: null,
    });

    expect(parsed).not.toHaveProperty("timeout");
    expect(parsed).not.toHaveProperty("excludeCredentials");
    expect(parsed).not.toHaveProperty("authenticatorSelection");
    expect(parsed).not.toHaveProperty("attestation");
    expect(parsed).not.toHaveProperty("attestationFormats");
    expect(parsed).not.toHaveProperty("extensions");
    expect(parsed).not.toHaveProperty("hints");
  });
});

describe("request options codec", () => {
  it("parses valid JSON options and converts challenge and allowed credential ids", () => {
    vi.stubGlobal("PublicKeyCredential", undefined);
    const parsed = parseRequestOptions({
      challenge: "AQID",
      rpId: "app.localhost",
      timeout: 60_000,
      userVerification: "required",
      allowCredentials: [{ type: "public-key", id: "BAU", transports: ["internal"] }],
    });

    expect([...parsed.challenge]).toEqual([1, 2, 3]);
    expect([...parsed.allowCredentials[0].id]).toEqual([4, 5]);
    expect(parsed.userVerification).toBe("required");
  });

  it("rejects missing and empty request challenges", () => {
    expect(() => parseRequestOptions({ rpId: "app.localhost" })).toThrow(TypeError);
    expect(() => parseRequestOptions({ challenge: "", rpId: "app.localhost" })).toThrow(TypeError);
  });

  it.each([
    ["non-array allowCredentials", "bad"],
    ["null descriptor", [null]],
    ["wrong descriptor type", [{ type: "password", id: "AQ" }]],
    ["empty descriptor id", [{ type: "public-key", id: "" }]],
    ["invalid descriptor id", [{ type: "public-key", id: "*" }]],
    ["non-string transport", [{ type: "public-key", id: "AQ", transports: [42] }]],
  ])("rejects %s", (_description, allowCredentials) => {
    expect(() => parseRequestOptions({ challenge: "AQID", allowCredentials })).toThrow(TypeError);
  });

  it("accepts absent optional fields", () => {
    vi.stubGlobal("PublicKeyCredential", undefined);
    const parsed = parseRequestOptions({ challenge: "AQID" });

    expect(parsed).not.toHaveProperty("allowCredentials");
    expect(parsed).not.toHaveProperty("rpId");
    expect(parsed).not.toHaveProperty("timeout");
    expect(parsed).not.toHaveProperty("userVerification");
  });

  it("omits null optional fields before using the browser parser", () => {
    vi.stubGlobal("PublicKeyCredential", undefined);
    const parsed = parseRequestOptions({
      challenge: "AQID",
      allowCredentials: null,
      rpId: null,
      timeout: null,
      userVerification: null,
      extensions: null,
      hints: null,
    });

    expect(parsed).not.toHaveProperty("allowCredentials");
    expect(parsed).not.toHaveProperty("rpId");
    expect(parsed).not.toHaveProperty("timeout");
    expect(parsed).not.toHaveProperty("userVerification");
    expect(parsed).not.toHaveProperty("extensions");
    expect(parsed).not.toHaveProperty("hints");
  });
});

describe("native and fallback codecs", () => {
  it("produces identical parsed assertion and attestation options with native helpers and fallback decoding", () => {
    const requestJson = {
      challenge: "AQID",
      allowCredentials: [{ type: "public-key", id: "BAU", transports: ["internal"] }],
    };
    const creationJson = {
      challenge: "AQID",
      rp: { id: "app.localhost", name: "Umaxica" },
      user: { id: "BAU", name: "user", displayName: "User" },
      pubKeyCredParams: [{ type: "public-key", alg: -7 }],
      excludeCredentials: [{ type: "public-key", id: "Bg" }],
    };

    vi.stubGlobal("PublicKeyCredential", {
      /** @param {{ challenge: string, allowCredentials?: Array<{ type: string, id: string, transports?: string[] }> }} options */
      parseRequestOptionsFromJSON(options) {
        return {
          ...options,
          challenge: new Uint8Array([1, 2, 3]).buffer,
          allowCredentials: (options.allowCredentials ?? []).map((item) => ({
            ...item,
            id: new Uint8Array([4, 5]).buffer,
          })),
        };
      },

      /** @param {{ challenge: string, user: { id: string, name: string, displayName: string }, excludeCredentials?: Array<{ type: string, id: string }> }} options */
      parseCreationOptionsFromJSON(options) {
        return {
          ...options,
          challenge: new Uint8Array([1, 2, 3]).buffer,
          user: { ...options.user, id: new Uint8Array([4, 5]).buffer },
          excludeCredentials: (options.excludeCredentials ?? []).map((item) => ({
            ...item,
            id: new Uint8Array([6]).buffer,
          })),
        };
      },
    });
    const nativeRequest = parseRequestOptions(requestJson);
    const nativeCreation = parseCreationOptions(creationJson);

    vi.stubGlobal("PublicKeyCredential", undefined);
    const fallbackRequest = parseRequestOptions(requestJson);
    const fallbackCreation = parseCreationOptions(creationJson);

    expect(nativeRequest).toEqual(fallbackRequest);
    expect(nativeCreation).toEqual(fallbackCreation);
  });

  it("serializes native toJSON assertion output identically to the local credential codec", () => {
    const fallback = serializeCredential(
      {
        id: "AQI",
        rawId: new Uint8Array([1, 2]).buffer,
        type: "public-key",
        response: {
          clientDataJSON: new Uint8Array([3]).buffer,
          authenticatorData: new Uint8Array([4, 5]).buffer,
          signature: new Uint8Array([6, 7]).buffer,
          userHandle: null,
        },
      },
      "assertion",
    );
    const native = serializeCredential(
      {
        id: "AQI",
        rawId: new Uint8Array([1, 2]).buffer,
        type: "public-key",
        response: {
          clientDataJSON: new Uint8Array([3]).buffer,
          authenticatorData: new Uint8Array([4, 5]).buffer,
          signature: new Uint8Array([6, 7]).buffer,
          userHandle: null,
        },
        toJSON: () => ({
          id: "AQI",
          rawId: "AQI",
          type: "public-key",
          response: {
            clientDataJSON: "Aw",
            authenticatorData: "BAU",
            signature: "Bgc",
            userHandle: null,
          },
        }),
      },
      "assertion",
    );

    expect(native).toEqual(fallback);
    expect(native.response.userHandle).toBeNull();
  });

  it("serializes native toJSON attestation output identically to the local credential codec", () => {
    const fallback = serializeCredential(
      {
        rawId: new Uint8Array([1, 2]).buffer,
        type: "public-key",
        authenticatorAttachment: "platform",
        getClientExtensionResults: () => ({ credProps: { rk: true } }),
        response: {
          clientDataJSON: new Uint8Array([3]).buffer,
          attestationObject: new Uint8Array([4, 5]).buffer,
          getTransports: () => ["internal"],
        },
      },
      "attestation",
    );
    const native = serializeCredential(
      {
        rawId: new Uint8Array([1, 2]).buffer,
        type: "public-key",
        authenticatorAttachment: "platform",
        getClientExtensionResults: () => ({ credProps: { rk: true } }),
        response: {
          clientDataJSON: new Uint8Array([3]).buffer,
          attestationObject: new Uint8Array([4, 5]).buffer,
          getTransports: () => ["internal"],
        },
        toJSON: () => ({
          id: "AQI",
          rawId: "AQI",
          type: "public-key",
          authenticatorAttachment: "platform",
          clientExtensionResults: { credProps: { rk: true } },
          response: { clientDataJSON: "Aw", attestationObject: "BAU", transports: ["internal"] },
        }),
      },
      "attestation",
    );

    expect(native).toEqual(fallback);
    expect(native.response.transports).toEqual(["internal"]);
  });
});
