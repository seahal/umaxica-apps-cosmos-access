/** @typedef {{ ok: boolean, status: number, json: () => Promise<unknown>, headers?: Headers, text?: () => Promise<string> }} FetchResponse */
/** @typedef {(input: RequestInfo | URL, init?: RequestInit) => Promise<FetchResponse>} Fetcher */
/** @typedef {{ challengeId: string, options: Record<string, unknown>, flowBinding?: string }} OptionsResponse */
/** @typedef {{ url: string, csrfToken: unknown, body?: URLSearchParams, signal?: AbortSignal, fetcher?: Fetcher }} FetchOptionsInput */
/** @typedef {{ mode: unknown, form: unknown, challengeId: unknown, credential: unknown, submitButton?: unknown, csrfToken?: unknown, fetcher?: Fetcher, navigate?: ((target: string) => void) }} DeliverResultInput */

export class PasskeyTransportError extends Error {
  /**
   * @param {number} status
   * @param {string | null} [serverMessage]
   */
  constructor(status, serverMessage = null) {
    super(serverMessage ?? `WebAuthn request failed with HTTP ${status}`);
    this.name = "PasskeyTransportError";
    /** @type {number} */
    this.status = status;
    /** @type {string | null} */
    this.serverMessage = serverMessage;
  }
}

export class PasskeyProtocolError extends Error {
  /** @param {string} message */
  constructor(message) {
    super(message);
    this.name = "PasskeyProtocolError";
  }
}

/**
 * @param {FetchOptionsInput} input
 * @returns {Promise<OptionsResponse>}
 */
export async function fetchOptions({ url, csrfToken, body, signal, fetcher }) {
  const targetUrl = sameOriginUrl(url);
  if (typeof csrfToken !== "string" || csrfToken.length === 0) {
    throw new TypeError("WebAuthn options request requires an authenticity token");
  }

  const request = selectedFetcher(fetcher);
  const response = await request(targetUrl, {
    method: "POST",
    headers: {
      Accept: "application/json",
      "X-CSRF-Token": csrfToken,
    },
    credentials: "same-origin",
    redirect: "error",
    ...(body === undefined ? {} : { body }),
    ...(signal === undefined ? {} : { signal }),
  });

  if (!response.ok) {
    if (response.status === 422) {
      throw new PasskeyTransportError(response.status, await inputErrorMessage(response));
    }
    throw new PasskeyTransportError(response.status);
  }

  const payload = await response.json();
  if (
    !isRecord(payload) ||
    typeof payload.challenge_id !== "string" ||
    payload.challenge_id.length === 0 ||
    !isRecord(payload.options)
  ) {
    throw new PasskeyProtocolError("WebAuthn options response is malformed");
  }

  const flowBinding = response.headers?.get("X-Auth-Flow-Binding");
  if (flowBinding && flowBinding.length > 768) {
    throw new PasskeyProtocolError("WebAuthn flow binding is malformed");
  }
  return {
    challengeId: payload.challenge_id,
    options: payload.options,
    ...(flowBinding ? { flowBinding } : {}),
  };
}

/**
 * @param {DeliverResultInput} input
 * @returns {Promise<{ form: HTMLFormElement, mode: "form" | "auto-form" } | { location: string, mode: "fetch" }>}
 */
export async function deliverResult({
  mode,
  form,
  challengeId,
  credential,
  submitButton,
  csrfToken,
  fetcher,
  navigate,
}) {
  if (mode !== "form" && mode !== "auto-form" && mode !== "fetch") {
    throw new TypeError("WebAuthn result delivery mode is unsupported");
  }
  if (typeof challengeId !== "string" || challengeId.length === 0) {
    throw new TypeError("WebAuthn result delivery requires a challenge id");
  }
  if (!isRecord(credential)) {
    throw new TypeError("WebAuthn result delivery requires a credential object");
  }

  const resultForm = requireForm(form);
  const resultField = credentialFieldName(credential);
  const challengeField = hiddenInput(resultForm, "challenge_id");
  const credentialInput = hiddenInput(resultForm, resultField);
  challengeField.value = challengeId;
  credentialInput.value = JSON.stringify(credential);

  if (mode === "form") {
    if (!(submitButton instanceof HTMLButtonElement)) {
      throw new TypeError("WebAuthn result form requires a submit button");
    }
    submitButton.disabled = false;
    return { form: resultForm, mode };
  }

  if (mode === "auto-form") {
    sameOriginUrl(resultForm.action);
    if (resultForm.method !== "post") {
      throw new TypeError("WebAuthn automatic form delivery requires POST");
    }
    resultForm.requestSubmit();
    return { form: resultForm, mode };
  }

  if (typeof csrfToken !== "string" || csrfToken.length === 0) {
    throw new TypeError("WebAuthn fetch result requires an authenticity token");
  }
  const targetUrl = sameOriginUrl(resultForm.action);
  const requestBody = new URLSearchParams();
  for (const [name, value] of new FormData(resultForm).entries()) {
    if (typeof value !== "string") {
      throw new TypeError("WebAuthn result form contains a non-text field");
    }
    requestBody.append(name, value);
  }

  const response = await selectedFetcher(fetcher)(targetUrl, {
    method: "POST",
    headers: {
      Accept: "application/json",
      "X-CSRF-Token": csrfToken,
    },
    credentials: "same-origin",
    redirect: "error",
    body: requestBody,
  });
  if (!response.ok) {
    throw new PasskeyTransportError(response.status);
  }

  const payload = await response.json();
  if (!isRecord(payload) || typeof payload.location !== "string" || payload.location.length === 0) {
    throw new PasskeyProtocolError("WebAuthn result response is missing its location");
  }

  const location = sameOriginUrl(payload.location);
  const follow = navigate ?? ((target) => globalThis.location.assign(target));
  follow(location);
  return { location, mode };
}

/** @param {unknown} credential @returns {"assertion_json" | "attestation_json"} */
function credentialFieldName(credential) {
  if (!isRecord(credential) || credential.type !== "public-key" || !isRecord(credential.response)) {
    throw new TypeError("WebAuthn result credential is malformed");
  }
  if (typeof credential.response.attestationObject === "string") {
    return "attestation_json";
  }
  if (typeof credential.response.authenticatorData === "string") {
    return "assertion_json";
  }
  throw new TypeError("WebAuthn result credential response is unsupported");
}

/**
 * @param {HTMLFormElement} form
 * @param {string} name
 * @returns {HTMLInputElement}
 */
function hiddenInput(form, name) {
  const input = form.elements.namedItem(name);
  if (!(input instanceof HTMLInputElement) || input.type !== "hidden") {
    throw new TypeError(`WebAuthn result form is missing its hidden ${name} field`);
  }
  return input;
}

/** @param {unknown} form @returns {HTMLFormElement} */
function requireForm(form) {
  if (!(form instanceof HTMLFormElement)) {
    throw new TypeError("WebAuthn result form is unavailable");
  }
  return form;
}

/** @param {unknown} value @returns {string} */
function sameOriginUrl(value) {
  if (typeof value !== "string" || value.length === 0 || !globalThis.location.origin) {
    throw new TypeError("WebAuthn transport requires a same-origin URL");
  }
  const target = new URL(value, globalThis.location.href);
  if (target.origin !== globalThis.location.origin) {
    throw new TypeError("WebAuthn transport URL must be same-origin");
  }
  return target.href;
}

/** @param {Fetcher | undefined} fetcher @returns {Fetcher} */
function selectedFetcher(fetcher) {
  const request = fetcher ?? globalThis.fetch;
  if (typeof request !== "function") {
    throw new TypeError("WebAuthn transport requires fetch");
  }
  return request;
}

/** @param {FetchResponse} response @returns {Promise<string | null>} */
async function inputErrorMessage(response) {
  const contentType = response.headers?.get("content-type")?.split(";")[0]?.trim();
  let message;
  if (contentType === "text/plain" && response.text) {
    message = await response.text();
  } else {
    const body = await responseJsonOrNull(response);
    message = isRecord(body) ? body.error : null;
  }
  return typeof message === "string" && message.trim().length > 0 && message.length <= 512
    ? message
    : null;
}

/** @param {FetchResponse} response @returns {Promise<unknown>} */
async function responseJsonOrNull(response) {
  try {
    return await response.json();
  } catch (error) {
    if (error instanceof SyntaxError) {
      return null;
    }
    throw error;
  }
}

/** @param {unknown} value @returns {value is Record<string, unknown>} */
function isRecord(value) {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}
