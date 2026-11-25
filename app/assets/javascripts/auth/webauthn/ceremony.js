// Propshaft replaces each call with a fingerprinted URL. Source imports resolve relative files.
/** @param {string} path */
const RAILS_ASSET_URL = (path) => path;

const { parseCreationOptions, parseRequestOptions, serializeCredential } = /** @type {typeof import("./codec.js")} */ (
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- Propshaft resolves this exact local module.
  await import(RAILS_ASSET_URL("./codec.js"))
);

/** @typedef {{ create?: CredentialsContainer["create"], get?: CredentialsContainer["get"] }} AuthCredentials */
/** @typedef {{ signal?: AbortSignal }} CeremonyConfig */
/** @typedef {Record<string, unknown>} SerializedCredential */

/**
 * @param {unknown} options
 * @param {AuthCredentials | undefined} credentials
 * @param {CeremonyConfig} [config]
 * @returns {Promise<SerializedCredential>}
 */
export async function register(options, credentials, { signal } = {}) {
  if (typeof credentials?.create !== "function") {
    throw new TypeError("WebAuthn credentials container does not support creation");
  }

  const publicKey = parseCreationOptions(options);
  const credential = await credentials.create({ publicKey, signal });
  if (credential === null) {
    throw new TypeError("WebAuthn credential creation returned no credential");
  }

  return serializeCredential(credential, "attestation");
}

/**
 * @param {unknown} options
 * @param {AuthCredentials | undefined} credentials
 * @param {CeremonyConfig} [config]
 * @returns {Promise<SerializedCredential>}
 */
export async function authenticate(options, credentials, { signal } = {}) {
  if (typeof credentials?.get !== "function") {
    throw new TypeError("WebAuthn credentials container does not support authentication");
  }

  const publicKey = parseRequestOptions(options);
  const credential = await credentials.get({ publicKey, signal });
  if (credential === null) {
    throw new TypeError("WebAuthn credential authentication returned no credential");
  }

  return serializeCredential(credential, "assertion");
}
