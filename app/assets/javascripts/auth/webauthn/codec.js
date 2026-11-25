const BASE64URL_ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
const USER_VERIFICATION_REQUIREMENTS = new Set(["discouraged", "preferred", "required"]);

/** @typedef {Record<string, unknown>} JsonRecord */
/** @typedef {{ type: "public-key", id: string, transports?: string[] }} CredentialDescriptorJson */
/** @typedef {{ type: "public-key", id: Uint8Array, transports?: string[] }} CredentialDescriptor */
/** @typedef {JsonRecord & { id: string, name: string }} RelyingPartyJson */
/** @typedef {JsonRecord & { id: string, name: string, displayName: string }} UserEntityJson */
/** @typedef {JsonRecord & { type: "public-key", alg: number }} CredentialParameterJson */
/** @typedef {JsonRecord & { challenge: string, rp: RelyingPartyJson, user: UserEntityJson, pubKeyCredParams: CredentialParameterJson[], timeout?: number, excludeCredentials?: CredentialDescriptorJson[], authenticatorSelection?: JsonRecord, attestation?: string, attestationFormats?: string[], extensions?: JsonRecord, hints?: string[] }} CreationOptionsJson */
/** @typedef {JsonRecord & { challenge: string, rpId?: string, timeout?: number, allowCredentials?: CredentialDescriptorJson[], userVerification?: string, extensions?: JsonRecord, hints?: string[] }} RequestOptionsJson */
/** @typedef {JsonRecord & { challenge: Uint8Array, rp: RelyingPartyJson, user: JsonRecord & { id: Uint8Array, name: string, displayName: string }, pubKeyCredParams: CredentialParameterJson[], excludeCredentials?: CredentialDescriptor[], authenticatorSelection?: JsonRecord, attestation?: string, attestationFormats?: string[], extensions?: JsonRecord, hints?: string[] }} ParsedCreationOptions */
/** @typedef {JsonRecord & { challenge: Uint8Array, rpId?: string, allowCredentials?: CredentialDescriptor[], userVerification?: string, extensions?: JsonRecord, hints?: string[] }} ParsedRequestOptions */
/** @typedef {"assertion" | "attestation"} CeremonyMode */

/**
 * @param {unknown} value
 * @returns {Uint8Array}
 */

export function decodeBase64Url(value) {
  if (typeof value !== "string") {
    throw new TypeError("base64url value must be a string");
  }
  if (value.length === 0) {
    return new Uint8Array();
  }
  if (!/^[A-Za-z0-9_-]+$/u.test(value) || value.length % 4 === 1) {
    throw new TypeError("base64url value is malformed");
  }

  /** @type {number[]} */
  const bytes = [];
  let accumulator = 0;
  let bitCount = 0;

  for (const character of value) {
    const digit = BASE64URL_ALPHABET.indexOf(character);
    if (digit === -1) {
      throw new TypeError("base64url value is malformed");
    }

    accumulator = (accumulator << 6) | digit;
    bitCount += 6;
    if (bitCount >= 8) {
      bitCount -= 8;
      bytes.push((accumulator >> bitCount) & 0xff);
      accumulator &= (1 << bitCount) - 1;
    }
  }

  if (accumulator !== 0) {
    throw new TypeError("base64url value has non-zero padding bits");
  }

  return Uint8Array.from(bytes);
}

/**
 * @param {unknown} value
 * @returns {string}
 */
export function encodeBase64Url(value) {
  const bytes = toBytes(value, "binary value");
  let result = "";
  let accumulator = 0;
  let bitCount = 0;

  for (const byte of bytes) {
    accumulator = (accumulator << 8) | byte;
    bitCount += 8;
    while (bitCount >= 6) {
      bitCount -= 6;
      result += BASE64URL_ALPHABET[(accumulator >> bitCount) & 0x3f];
      accumulator &= (1 << bitCount) - 1;
    }
  }

  if (bitCount > 0) {
    result += BASE64URL_ALPHABET[(accumulator << (6 - bitCount)) & 0x3f];
  }

  return result;
}

/**
 * @param {unknown} options
 * @returns {ParsedCreationOptions}
 */
export function parseCreationOptions(options) {
  const validated = validateCreationOptions(options);
  const publicKeyCredential = /** @type {unknown} */ (
    Reflect.get(globalThis, "PublicKeyCredential")
  );
  /** @type {unknown} */
  const nativeCandidate =
    typeof publicKeyCredential === "function"
      ? Reflect.get(publicKeyCredential, "parseCreationOptionsFromJSON")
      : undefined;
  const parsed = isCreationOptionsParser(nativeCandidate)
    ? nativeCandidate.call(publicKeyCredential, validated)
    : fallbackCreationOptions(validated);

  return normalizeParsedCreationOptions(parsed, validated);
}

/**
 * @param {unknown} options
 * @returns {ParsedRequestOptions}
 */
export function parseRequestOptions(options) {
  const validated = validateRequestOptions(options);
  const publicKeyCredential = /** @type {unknown} */ (
    Reflect.get(globalThis, "PublicKeyCredential")
  );
  /** @type {unknown} */
  const nativeCandidate =
    typeof publicKeyCredential === "function"
      ? Reflect.get(publicKeyCredential, "parseRequestOptionsFromJSON")
      : undefined;
  const parsed = isRequestOptionsParser(nativeCandidate)
    ? nativeCandidate.call(publicKeyCredential, validated)
    : fallbackRequestOptions(validated);

  return normalizeParsedRequestOptions(parsed, validated);
}

/**
 * @param {unknown} credential
 * @param {unknown} mode
 * @returns {JsonRecord}
 */
export function serializeCredential(credential, mode) {
  if (mode !== "assertion" && mode !== "attestation") {
    throw new TypeError("WebAuthn credential mode is unsupported");
  }

  const source = requireRecord(credential, "credential");
  const response = requireRecord(source.response, "credential response");
  const { toJSON } = source;
  const nativeJson = isToJsonMethod(toJSON)
    ? requireRecord(toJSON.call(source), "serialized credential")
    : null;
  const rawId = toBytes(source.rawId, "credential rawId");
  if (rawId.byteLength === 0) {
    throw new TypeError("credential rawId must not be empty");
  }

  const encodedRawId = encodeBase64Url(rawId);
  if (nativeJson) {
    if (
      nativeJson.type !== "public-key" ||
      typeof nativeJson.id !== "string" ||
      typeof nativeJson.rawId !== "string"
    ) {
      throw new TypeError("serialized credential identity is malformed");
    }
    if (
      encodeBase64Url(decodeBase64Url(nativeJson.id)) !== encodedRawId ||
      encodeBase64Url(decodeBase64Url(nativeJson.rawId)) !== encodedRawId
    ) {
      throw new TypeError("serialized credential identity does not match rawId");
    }
  }
  if (source.type !== "public-key" || (nativeJson && nativeJson.type !== source.type)) {
    throw new TypeError("credential type is unsupported");
  }

  const nativeResponse = nativeJson
    ? requireRecord(nativeJson.response, "serialized credential response")
    : null;
  /** @type {JsonRecord} */
  const serializedResponse = {
    clientDataJSON: serializeBinaryField(nativeResponse, response, "clientDataJSON"),
  };

  if (mode === "assertion") {
    serializedResponse.authenticatorData = serializeBinaryField(
      nativeResponse,
      response,
      "authenticatorData",
    );
    serializedResponse.signature = serializeBinaryField(nativeResponse, response, "signature");
    serializedResponse.userHandle = serializeNullableBinaryField(
      nativeResponse,
      response,
      "userHandle",
    );

    return {
      id: encodedRawId,
      rawId: encodedRawId,
      response: serializedResponse,
      type: "public-key",
    };
  }

  serializedResponse.attestationObject = serializeBinaryField(
    nativeResponse,
    response,
    "attestationObject",
  );
  serializedResponse.transports = serializeTransports(nativeResponse, response);
  const authenticatorAttachment = nativeJson
    ? nativeJson.authenticatorAttachment
    : source.authenticatorAttachment;
  if (
    authenticatorAttachment !== null &&
    authenticatorAttachment !== undefined &&
    authenticatorAttachment !== "cross-platform" &&
    authenticatorAttachment !== "platform"
  ) {
    throw new TypeError("credential authenticator attachment is unsupported");
  }
  const { getClientExtensionResults } = source;
  const extensionResults = nativeJson
    ? nativeJson.clientExtensionResults
    : isGetClientExtensionResultsMethod(getClientExtensionResults)
      ? getClientExtensionResults.call(source)
      : undefined;
  if (!isRecord(extensionResults)) {
    throw new TypeError("credential extension results are malformed");
  }

  return {
    authenticatorAttachment: authenticatorAttachment ?? null,
    clientExtensionResults: extensionResults,
    id: encodedRawId,
    rawId: encodedRawId,
    response: serializedResponse,
    type: "public-key",
  };
}

/**
 * @param {unknown} options
 * @returns {CreationOptionsJson}
 */
function validateCreationOptions(options) {
  const source = requireRecord(options, "creation options");
  const cleaned = copyWithoutNulls(source, [
    "attestation",
    "attestationFormats",
    "authenticatorSelection",
    "excludeCredentials",
    "extensions",
    "hints",
    "timeout",
  ]);
  const challenge = validateChallenge(cleaned.challenge);

  const relyingParty = requireRecord(cleaned.rp, "creation options rp");
  const relyingPartyId = requireNonEmptyString(relyingParty.id, "creation options rp.id");
  const relyingPartyName = requireNonEmptyString(relyingParty.name, "creation options rp.name");

  const user = requireRecord(cleaned.user, "creation options user");
  const userId = requireNonEmptyString(user.id, "creation options user.id");
  const userIdBytes = decodeBase64Url(userId);
  if (userIdBytes.byteLength < 1 || userIdBytes.byteLength > 64) {
    throw new TypeError("creation options user.id must contain between 1 and 64 bytes");
  }
  const userName = requireNonEmptyString(user.name, "creation options user.name");
  const userDisplayName = requireNonEmptyString(
    user.displayName,
    "creation options user.displayName",
  );

  const parameters = cleaned.pubKeyCredParams;
  if (!isUnknownArray(parameters) || parameters.length === 0) {
    throw new TypeError("creation options pubKeyCredParams must be a non-empty array");
  }
  const pubKeyCredParams = parameters.map((parameter, index) => {
    const item = requireRecord(parameter, `creation options pubKeyCredParams[${index}]`);
    const algorithm = item.alg;
    if (
      item.type !== "public-key" ||
      typeof algorithm !== "number" ||
      !Number.isSafeInteger(algorithm)
    ) {
      throw new TypeError(`creation options pubKeyCredParams[${index}] is malformed`);
    }
    return { ...item, type: "public-key", alg: algorithm };
  });

  /** @type {CreationOptionsJson} */
  const result = {
    challenge,
    rp: { ...relyingParty, id: relyingPartyId, name: relyingPartyName },
    user: { ...user, id: userId, name: userName, displayName: userDisplayName },
    pubKeyCredParams,
  };
  if (cleaned.timeout !== undefined) {
    result.timeout = validateTimeout(cleaned.timeout, "creation options timeout");
  }
  if (cleaned.excludeCredentials !== undefined) {
    result.excludeCredentials = validateCredentialDescriptors(
      cleaned.excludeCredentials,
      "excludeCredentials",
    );
  }
  if (cleaned.authenticatorSelection !== undefined) {
    result.authenticatorSelection = validateAuthenticatorSelection(cleaned.authenticatorSelection);
  }
  if (cleaned.attestation !== undefined) {
    if (
      typeof cleaned.attestation !== "string" ||
      !["direct", "enterprise", "indirect", "none"].includes(cleaned.attestation)
    ) {
      throw new TypeError("creation options attestation is unsupported");
    }
    result.attestation = cleaned.attestation;
  }
  if (cleaned.attestationFormats !== undefined) {
    result.attestationFormats = validateStringArray(
      cleaned.attestationFormats,
      "creation options attestationFormats",
    );
  }
  if (cleaned.hints !== undefined) {
    result.hints = validateStringArray(cleaned.hints, "creation options hints");
  }
  if (cleaned.extensions !== undefined) {
    result.extensions = requireRecord(cleaned.extensions, "creation options extensions");
  }

  return result;
}

/**
 * @param {unknown} options
 * @returns {RequestOptionsJson}
 */
function validateRequestOptions(options) {
  const source = requireRecord(options, "request options");
  const cleaned = copyWithoutNulls(source, [
    "allowCredentials",
    "extensions",
    "hints",
    "rpId",
    "timeout",
    "userVerification",
  ]);
  const challenge = validateChallenge(cleaned.challenge);

  /** @type {RequestOptionsJson} */
  const result = { challenge };
  if (cleaned.rpId !== undefined) {
    result.rpId = requireNonEmptyString(cleaned.rpId, "request options rpId");
  }
  if (cleaned.timeout !== undefined) {
    result.timeout = validateTimeout(cleaned.timeout, "request options timeout");
  }
  if (cleaned.allowCredentials !== undefined) {
    result.allowCredentials = validateCredentialDescriptors(
      cleaned.allowCredentials,
      "allowCredentials",
    );
  }
  if (cleaned.userVerification !== undefined) {
    if (
      typeof cleaned.userVerification !== "string" ||
      !USER_VERIFICATION_REQUIREMENTS.has(cleaned.userVerification)
    ) {
      throw new TypeError("request options userVerification is unsupported");
    }
    result.userVerification = cleaned.userVerification;
  }
  if (cleaned.hints !== undefined) {
    result.hints = validateStringArray(cleaned.hints, "request options hints");
  }
  if (cleaned.extensions !== undefined) {
    result.extensions = requireRecord(cleaned.extensions, "request options extensions");
  }

  return result;
}

/**
 * @param {unknown} value
 * @returns {string}
 */
function validateChallenge(value) {
  const challenge = decodeBase64Url(requireNonEmptyString(value, "challenge"));
  if (challenge.byteLength === 0) {
    throw new TypeError("challenge must not be empty");
  }
  return encodeBase64Url(challenge);
}

/**
 * @param {unknown} value
 * @param {string} fieldName
 * @returns {CredentialDescriptorJson[]}
 */
function validateCredentialDescriptors(value, fieldName) {
  if (!isUnknownArray(value)) {
    throw new TypeError(`${fieldName} must be an array`);
  }

  return value.map((descriptor, index) => {
    const item = requireRecord(descriptor, `${fieldName}[${index}]`);
    if (item.type !== "public-key") {
      throw new TypeError(`${fieldName}[${index}].type must be public-key`);
    }
    const id = requireNonEmptyString(item.id, `${fieldName}[${index}].id`);
    const decodedId = decodeBase64Url(id);
    if (decodedId.byteLength === 0) {
      throw new TypeError(`${fieldName}[${index}].id must not be empty`);
    }

    /** @type {CredentialDescriptorJson} */
    const descriptorJson = { type: "public-key", id };
    if (item.transports !== undefined && item.transports !== null) {
      if (
        !isStringArray(item.transports) ||
        item.transports.some((transport) => transport.length === 0)
      ) {
        throw new TypeError(`${fieldName}[${index}].transports is malformed`);
      }
      descriptorJson.transports = item.transports;
    }
    return descriptorJson;
  });
}

/**
 * @param {unknown} value
 * @returns {JsonRecord}
 */
function validateAuthenticatorSelection(value) {
  const selection = requireRecord(value, "creation options authenticatorSelection");
  const cleaned = copyWithoutNulls(selection, [
    "authenticatorAttachment",
    "residentKey",
    "requireResidentKey",
    "userVerification",
  ]);
  /** @type {JsonRecord} */
  const result = {};
  if (
    cleaned.authenticatorAttachment !== undefined &&
    cleaned.authenticatorAttachment !== "cross-platform" &&
    cleaned.authenticatorAttachment !== "platform"
  ) {
    throw new TypeError(
      "creation options authenticatorSelection.authenticatorAttachment is unsupported",
    );
  }
  if (cleaned.authenticatorAttachment !== undefined) {
    result.authenticatorAttachment = cleaned.authenticatorAttachment;
  }
  if (
    cleaned.residentKey !== undefined &&
    (typeof cleaned.residentKey !== "string" ||
      !["discouraged", "preferred", "required"].includes(cleaned.residentKey))
  ) {
    throw new TypeError("creation options authenticatorSelection.residentKey is unsupported");
  }
  if (cleaned.residentKey !== undefined) {
    result.residentKey = cleaned.residentKey;
  }
  if (cleaned.requireResidentKey !== undefined && typeof cleaned.requireResidentKey !== "boolean") {
    throw new TypeError(
      "creation options authenticatorSelection.requireResidentKey must be boolean",
    );
  }
  if (cleaned.requireResidentKey !== undefined) {
    result.requireResidentKey = cleaned.requireResidentKey;
  }
  if (
    cleaned.userVerification !== undefined &&
    (typeof cleaned.userVerification !== "string" ||
      !USER_VERIFICATION_REQUIREMENTS.has(cleaned.userVerification))
  ) {
    throw new TypeError("creation options authenticatorSelection.userVerification is unsupported");
  }
  if (cleaned.userVerification !== undefined) {
    result.userVerification = cleaned.userVerification;
  }
  return result;
}

/**
 * @param {unknown} value
 * @param {string} fieldName
 * @returns {number}
 */
function validateTimeout(value, fieldName) {
  if (typeof value !== "number" || !Number.isSafeInteger(value) || value < 1) {
    throw new TypeError(`${fieldName} must be a positive safe integer`);
  }
  return value;
}

/**
 * @param {unknown} value
 * @param {string} fieldName
 * @returns {string[]}
 */
function validateStringArray(value, fieldName) {
  if (!isStringArray(value) || value.some((item) => item.length === 0)) {
    throw new TypeError(`${fieldName} must contain non-empty strings`);
  }
  return value;
}

/**
 * @param {CreationOptionsJson} options
 * @returns {ParsedCreationOptions}
 */
function fallbackCreationOptions(options) {
  const parsed = {
    ...options,
    challenge: decodeBase64Url(options.challenge),
    user: { ...options.user, id: decodeBase64Url(options.user.id) },
  };
  if (options.excludeCredentials !== undefined) {
    parsed.excludeCredentials = options.excludeCredentials.map((descriptor) => ({
      ...descriptor,
      id: decodeBase64Url(descriptor.id),
    }));
  }
  return parsed;
}

/**
 * @param {RequestOptionsJson} options
 * @returns {ParsedRequestOptions}
 */
function fallbackRequestOptions(options) {
  const parsed = { ...options, challenge: decodeBase64Url(options.challenge) };
  if (options.allowCredentials !== undefined) {
    parsed.allowCredentials = options.allowCredentials.map((descriptor) => ({
      ...descriptor,
      id: decodeBase64Url(descriptor.id),
    }));
  }
  return parsed;
}

/**
 * @param {unknown} options
 * @param {CreationOptionsJson} validated
 * @returns {ParsedCreationOptions}
 */
function normalizeParsedCreationOptions(options, validated) {
  const parsed = requireRecord(options, "creation options parser result");
  const challenge = toBytes(parsed.challenge, "creation options parser challenge");
  if (challenge.byteLength === 0) {
    throw new TypeError("creation options parser challenge must not be empty");
  }
  if (encodeBase64Url(challenge) !== validated.challenge) {
    throw new TypeError("creation options parser changed the challenge");
  }

  const user = requireRecord(parsed.user, "creation options parser user");
  const userId = toBytes(user.id, "creation options parser user.id");
  if (encodeBase64Url(userId) !== validated.user.id) {
    throw new TypeError("creation options parser changed user.id");
  }
  const normalized = {
    ...validated,
    challenge,
    user: { ...validated.user, id: userId },
  };
  if (validated.excludeCredentials !== undefined) {
    normalized.excludeCredentials = normalizeParsedDescriptors(
      parsed.excludeCredentials,
      validated.excludeCredentials,
      "excludeCredentials",
    );
  }
  return normalized;
}

/**
 * @param {unknown} options
 * @param {RequestOptionsJson} validated
 * @returns {ParsedRequestOptions}
 */
function normalizeParsedRequestOptions(options, validated) {
  const parsed = requireRecord(options, "request options parser result");
  const challenge = toBytes(parsed.challenge, "request options parser challenge");
  if (challenge.byteLength === 0 || encodeBase64Url(challenge) !== validated.challenge) {
    throw new TypeError("request options parser changed the challenge");
  }
  const normalized = { ...validated, challenge };
  if (validated.allowCredentials !== undefined) {
    normalized.allowCredentials = normalizeParsedDescriptors(
      parsed.allowCredentials,
      validated.allowCredentials,
      "allowCredentials",
    );
  }
  return normalized;
}

/**
 * @param {unknown} value
 * @param {CredentialDescriptorJson[]} expected
 * @param {string} fieldName
 * @returns {CredentialDescriptor[]}
 */
function normalizeParsedDescriptors(value, expected, fieldName) {
  if (!isUnknownArray(value) || value.length !== expected.length) {
    throw new TypeError(`${fieldName} parser result must be an array`);
  }
  return value.map((descriptor, index) => {
    const item = requireRecord(descriptor, `${fieldName}[${index}] parser result`);
    const expectedDescriptor = expected.at(index);
    if (!expectedDescriptor) {
      throw new TypeError(`${fieldName}[${index}] parser result has no matching input`);
    }
    if (item.type !== "public-key") {
      throw new TypeError(`${fieldName}[${index}].type parser result is malformed`);
    }
    const id = toBytes(item.id, `${fieldName}[${index}].id parser result`);
    if (encodeBase64Url(id) !== expectedDescriptor.id) {
      throw new TypeError(`${fieldName}[${index}].id parser result does not match its input`);
    }
    return { ...expectedDescriptor, id };
  });
}

/**
 * @param {JsonRecord | null} nativeResponse
 * @param {JsonRecord} response
 * @param {string} fieldName
 * @returns {string}
 */
function serializeBinaryField(nativeResponse, response, fieldName) {
  const nativeValue = nativeResponse?.[fieldName];
  const value = nativeValue === undefined ? response[fieldName] : nativeValue;
  const bytes =
    typeof value === "string"
      ? decodeBase64Url(value)
      : toBytes(value, `credential response ${fieldName}`);
  if (bytes.byteLength === 0) {
    throw new TypeError(`credential response ${fieldName} must not be empty`);
  }
  return encodeBase64Url(bytes);
}

/**
 * @param {JsonRecord | null} nativeResponse
 * @param {JsonRecord} response
 * @param {string} fieldName
 * @returns {string | null}
 */
function serializeNullableBinaryField(nativeResponse, response, fieldName) {
  const nativeValue = nativeResponse?.[fieldName];
  const value = nativeValue === undefined ? response[fieldName] : nativeValue;
  if (value === null) {
    return null;
  }
  return encodeBase64Url(
    typeof value === "string"
      ? decodeBase64Url(value)
      : toBytes(value, `credential response ${fieldName}`),
  );
}

/**
 * @param {JsonRecord | null} nativeResponse
 * @param {JsonRecord} response
 * @returns {string[]}
 */
function serializeTransports(nativeResponse, response) {
  const nativeValue = nativeResponse?.transports;
  const { getTransports } = response;
  const fallbackValue = isGetTransportsMethod(getTransports) ? getTransports.call(response) : [];
  const value = nativeValue === undefined ? fallbackValue : nativeValue;
  if (!isStringArray(value)) {
    throw new TypeError("credential response transports are malformed");
  }
  return [...value];
}

/**
 * @param {unknown} value
 * @param {string} fieldName
 * @returns {Uint8Array}
 */
function toBytes(value, fieldName) {
  if (value instanceof ArrayBuffer) {
    return new Uint8Array(value);
  }
  if (ArrayBuffer.isView(value)) {
    return new Uint8Array(value.buffer, value.byteOffset, value.byteLength);
  }
  throw new TypeError(`${fieldName} must be an ArrayBuffer or ArrayBufferView`);
}

/**
 * @param {unknown} value
 * @param {string} fieldName
 * @returns {JsonRecord}
 */
function requireRecord(value, fieldName) {
  if (!isRecord(value)) {
    throw new TypeError(`${fieldName} must be an object`);
  }
  return value;
}

/**
 * @param {unknown} value
 * @param {string} fieldName
 * @returns {string}
 */
function requireNonEmptyString(value, fieldName) {
  if (typeof value !== "string" || value.length === 0) {
    throw new TypeError(`${fieldName} must be a non-empty string`);
  }
  return value;
}

/**
 * @param {JsonRecord} source
 * @param {string[]} optionalFields
 * @returns {JsonRecord}
 */
function copyWithoutNulls(source, optionalFields) {
  const copy = { ...source };
  for (const field of optionalFields) {
    if (copy[field] === null || copy[field] === undefined) {
      delete copy[field];
    }
  }
  return copy;
}

/**
 * @param {unknown} value
 * @returns {value is JsonRecord}
 */
function isRecord(value) {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

/**
 * @param {unknown} value
 * @returns {value is unknown[]}
 */
function isUnknownArray(value) {
  return Array.isArray(value);
}

/**
 * @param {unknown} value
 * @returns {value is string[]}
 */
function isStringArray(value) {
  return isUnknownArray(value) && value.every((item) => typeof item === "string");
}

/**
 * @param {unknown} value
 * @returns {value is (options: CreationOptionsJson) => unknown}
 */
function isCreationOptionsParser(value) {
  return typeof value === "function";
}

/**
 * @param {unknown} value
 * @returns {value is (options: RequestOptionsJson) => unknown}
 */
function isRequestOptionsParser(value) {
  return typeof value === "function";
}

/**
 * @param {unknown} value
 * @returns {value is () => unknown}
 */
function isToJsonMethod(value) {
  return typeof value === "function";
}

/**
 * @param {unknown} value
 * @returns {value is () => unknown}
 */
function isGetClientExtensionResultsMethod(value) {
  return typeof value === "function";
}

/**
 * @param {unknown} value
 * @returns {value is () => string[]}
 */
function isGetTransportsMethod(value) {
  return typeof value === "function";
}
