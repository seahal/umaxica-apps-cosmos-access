// Propshaft replaces each call with a fingerprinted URL. Source imports resolve relative files.
/** @param {string} path */
const RAILS_ASSET_URL = (path) => path;

const { authenticate, register } = /** @type {typeof import("./ceremony.js")} */ (
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- Propshaft resolves this exact local module.
  await import(RAILS_ASSET_URL("./ceremony.js"))
);
const { PasskeyTransportError, deliverResult, fetchOptions } =
  /** @type {typeof import("./transport.js")} */ (
    // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- Propshaft resolves this exact local module.
    await import(RAILS_ASSET_URL("./transport.js"))
  );

/** @typedef {"alreadyRegistered" | "cancelled" | "checking" | "ended" | "failed" | "inputError" | "unsupported" | "verified"} MessageName */
/** @typedef {Record<MessageName, string>} Messages */
/** @typedef {{ create?: CredentialsContainer["create"], get?: CredentialsContainer["get"] }} AuthCredentials */
/** @typedef {{ ok: boolean, status: number, json: () => Promise<unknown>, headers?: Headers, text?: () => Promise<string> }} FetchResponse */
/** @typedef {(input: RequestInfo | URL, init?: RequestInit) => Promise<FetchResponse>} Fetcher */

/** @type {Record<MessageName, string>} */
const MESSAGE_DATASETS = {
  alreadyRegistered: "webauthnMessageAlreadyRegistered",
  cancelled: "webauthnMessageCancelled",
  checking: "webauthnMessageChecking",
  ended: "webauthnMessageEnded",
  failed: "webauthnMessageFailed",
  inputError: "webauthnMessageInputError",
  unsupported: "webauthnMessageUnsupported",
  verified: "webauthnMessageVerified",
};

/**
 * Bind WebAuthn controls contained by a document or an element.
 *
 * @param {Document | Element} root
 * @param {{ credentials?: AuthCredentials | undefined, publicKeyCredential?: unknown, fetcher?: Fetcher | undefined, navigate?: ((target: string) => void) | undefined }} [dependencies]
 * @returns {() => void}
 */
export function bindAuthPasskeyCeremonies(
  root,
  {
    credentials = Reflect.get(globalThis.navigator, "credentials"),
    publicKeyCredential = Reflect.get(globalThis, "PublicKeyCredential"),
    fetcher = globalThis.fetch,
    navigate,
  } = {},
) {
  if (!(root instanceof Document || root instanceof Element)) {
    throw new TypeError("WebAuthn binding root must support querySelectorAll");
  }

  /** @type {HTMLElement[]} */
  const containers = [];
  if (root instanceof HTMLElement && root.matches("[data-webauthn-mode]")) {
    containers.push(root);
  }
  for (const candidate of root.querySelectorAll("[data-webauthn-mode]")) {
    if (!(candidate instanceof HTMLElement)) {
      throw new TypeError("WebAuthn binding container must be an HTML element");
    }
    containers.push(candidate);
  }

  const disposers = containers.map((container) =>
    bindContainer(container, {
      credentials,
      fetcher,
      navigate,
      publicKeyCredential,
    }),
  );

  return () => {
    for (const dispose of disposers) {
      dispose();
    }
  };
}

/**
 * @param {HTMLElement} container
 * @param {{ credentials?: AuthCredentials | undefined, fetcher?: Fetcher | undefined, navigate?: ((target: string) => void) | undefined, publicKeyCredential?: unknown }} dependencies
 * @returns {() => void}
 */
function bindContainer(container, { credentials, fetcher, navigate, publicKeyCredential }) {
  const mode = requiredDataset(container, "webauthnMode");
  if (mode !== "assertion" && mode !== "attestation") {
    throw new TypeError("WebAuthn binding mode must be assertion or attestation");
  }

  const optionsUrl = requiredDataset(container, "webauthnOptionsUrl");
  const beginButton = requireButton(
    requiredElement(container, "[data-webauthn-begin]", "begin button"),
    "begin button",
  );
  const status = requiredElement(container, "[data-webauthn-status]", "status element");
  const form = requireForm(requiredElement(container, "form[data-webauthn-submit]", "result form"));
  const submitMode = form.dataset.webauthnSubmit;
  if (submitMode !== "form" && submitMode !== "auto-form" && submitMode !== "fetch") {
    throw new TypeError("WebAuthn binding submit mode is unsupported");
  }
  const tokenInput = requiredHiddenInput(form, "authenticity_token");
  const challengeInput = requiredHiddenInput(form, "challenge_id");
  const payloadInputName = mode === "assertion" ? "assertion_json" : "attestation_json";
  const payloadInput = requiredHiddenInput(form, payloadInputName);
  const resultButton =
    submitMode === "form"
      ? requireButton(
          requiredElement(form, "[data-webauthn-result]", "result submit button"),
          "result submit button",
        )
      : null;
  const messages = readMessages(container);
  const credentialMethod = mode === "assertion" ? "get" : "create";

  if (
    !publicKeyCredential ||
    typeof credentials?.[credentialMethod] !== "function" ||
    typeof globalThis.AbortController !== "function"
  ) {
    status.textContent = messages.unsupported;
    return () => {};
  }

  /** @type {AbortController | null} */
  let activeAbortController = null;
  /** @type {(event: MouseEvent) => void} */
  const onBegin = () => {
    if (activeAbortController !== null) {
      return;
    }
    void beginCeremony();
  };
  /** @type {() => void} */
  const onPageHide = () => {
    activeAbortController?.abort();
  };
  beginButton.addEventListener("click", onBegin);
  globalThis.addEventListener("pagehide", onPageHide);

  async function beginCeremony() {
    const abortController = new AbortController();
    activeAbortController = abortController;
    beginButton.disabled = true;
    if (resultButton) {
      resultButton.disabled = true;
    }
    challengeInput.value = "";
    payloadInput.value = "";
    status.textContent = messages.checking;

    let ended = false;
    let completed = false;
    try {
      const request = await fetchOptions({
        url: optionsUrl,
        csrfToken: tokenInput.value,
        body: optionsRequestBody(container),
        signal: abortController.signal,
        fetcher,
      }).finally(() => resetTurnstile(container));
      abortController.signal.throwIfAborted();
      challengeInput.value = request.challengeId;
      if (request.flowBinding) {
        const action = new URL(form.action, globalThis.location.href);
        if (action.origin !== globalThis.location.origin) {
          throw new TypeError("WebAuthn result form must be same-origin");
        }
        action.searchParams.set("fb", request.flowBinding);
        form.action = action.href;
        const cancelForm = container.querySelector("[data-webauthn-flow-cancellation] form");
        if (cancelForm instanceof HTMLFormElement) {
          const cancel = new URL(cancelForm.action, globalThis.location.href);
          if (cancel.origin !== globalThis.location.origin) {
            throw new TypeError("WebAuthn cancellation form must be same-origin");
          }
          cancel.searchParams.set("fb", request.flowBinding);
          cancelForm.action = cancel.href;
        }
      }

      const credential =
        mode === "assertion"
          ? await authenticate(request.options, credentials, { signal: abortController.signal })
          : await register(request.options, credentials, { signal: abortController.signal });

      abortController.signal.throwIfAborted();
      await deliverResult({
        mode: submitMode,
        form,
        challengeId: request.challengeId,
        credential,
        submitButton: resultButton,
        csrfToken: tokenInput.value,
        fetcher,
        navigate,
      });
      if (submitMode !== "auto-form") {
        status.textContent = messages.verified;
      }
      completed = true;
    } catch (error) {
      if (abortController.signal.aborted) {
        status.textContent = messages.cancelled;
        return;
      }
      if (error instanceof PasskeyTransportError && error.status === 410) {
        status.textContent = messages.ended;
        beginButton.disabled = true;
        if (resultButton) {
          resultButton.disabled = true;
        }
        ended = true;
      } else if (error instanceof PasskeyTransportError && error.status === 422) {
        status.textContent = error.serverMessage ?? messages.inputError;
      } else if (errorName(error) === "NotAllowedError") {
        status.textContent = messages.cancelled;
      } else if (errorName(error) === "InvalidStateError") {
        status.textContent = messages.alreadyRegistered;
      } else {
        status.textContent = messages.failed;
      }
    } finally {
      if (activeAbortController === abortController) {
        activeAbortController = null;
      }
      if (!ended && !completed) {
        beginButton.disabled = false;
      }
      if (!completed && resultButton) {
        resultButton.disabled = true;
      }
    }
  }

  return () => {
    beginButton.removeEventListener("click", onBegin);
    globalThis.removeEventListener("pagehide", onPageHide);
    activeAbortController?.abort();
  };
}

/**
 * @param {HTMLElement} container
 * @returns {URLSearchParams | undefined}
 */
function optionsRequestBody(container) {
  const selected = container.querySelector('input[name="identifier_type"]:checked');
  if (!selected) {
    return undefined;
  }
  if (!(selected instanceof HTMLInputElement)) {
    throw new TypeError("WebAuthn sign-in identifier selector is malformed");
  }

  /** @type {"email" | "telephone"} */
  let identifierName;
  if (selected.value === "email") {
    identifierName = "email";
  } else if (selected.value === "telephone") {
    identifierName = "telephone";
  } else {
    throw new TypeError("WebAuthn sign-in identifier type is unsupported");
  }

  const identifierInput = container.querySelector(`[name="${identifierName}"]`);
  if (!(identifierInput instanceof HTMLInputElement)) {
    throw new TypeError(`WebAuthn sign-in ${identifierName} field is unavailable`);
  }

  const body = new URLSearchParams({
    identifier_type: selected.value,
    [identifierName]: identifierInput.value,
  });
  const turnstile = container.querySelector("[data-webauthn-turnstile]");
  if (turnstile) {
    const tokenInput = turnstile.querySelector('input[name="cf-turnstile-response"]');
    body.append(
      "cf-turnstile-response",
      tokenInput instanceof HTMLInputElement ? tokenInput.value : "",
    );
  }
  return body;
}

/**
 * A Turnstile token is single-use, so each options request needs a fresh one.
 * @param {HTMLElement} container
 */
function resetTurnstile(container) {
  const turnstile = container.querySelector("[data-webauthn-turnstile]");
  /** @type {unknown} */
  const api = Reflect.get(globalThis, "turnstile");
  if (!turnstile || typeof api !== "object" || api === null) {
    return;
  }
  /** @type {unknown} */
  const reset = Reflect.get(api, "reset");
  if (typeof reset === "function") {
    Reflect.apply(reset, api, [turnstile]);
  }
}

/**
 * @param {HTMLElement} container
 * @returns {Messages}
 */
function readMessages(container) {
  return {
    alreadyRegistered: requiredDataset(container, MESSAGE_DATASETS.alreadyRegistered),
    cancelled: requiredDataset(container, MESSAGE_DATASETS.cancelled),
    checking: requiredDataset(container, MESSAGE_DATASETS.checking),
    ended: requiredDataset(container, MESSAGE_DATASETS.ended),
    failed: requiredDataset(container, MESSAGE_DATASETS.failed),
    inputError: requiredDataset(container, MESSAGE_DATASETS.inputError),
    unsupported: requiredDataset(container, MESSAGE_DATASETS.unsupported),
    verified: requiredDataset(container, MESSAGE_DATASETS.verified),
  };
}

/**
 * @param {HTMLElement} element
 * @param {string} name
 * @returns {string}
 */
function requiredDataset(element, name) {
  const value = element.dataset[name];
  if (typeof value !== "string" || value.length === 0) {
    throw new TypeError(`WebAuthn binding requires data-${name}`);
  }
  return value;
}

/**
 * @param {ParentNode} root
 * @param {string} selector
 * @param {string} description
 * @returns {Element}
 */
function requiredElement(root, selector, description) {
  const element = root.querySelector(selector);
  if (!element) {
    throw new TypeError(`WebAuthn binding requires its ${description}`);
  }
  return element;
}

/**
 * @param {Element} element
 * @param {string} description
 * @returns {HTMLButtonElement}
 */
function requireButton(element, description) {
  if (!(element instanceof HTMLButtonElement)) {
    throw new TypeError(`WebAuthn binding requires its ${description} to be a button`);
  }
  return element;
}

/** @param {Element} element @returns {HTMLFormElement} */
function requireForm(element) {
  if (!(element instanceof HTMLFormElement)) {
    throw new TypeError("WebAuthn binding result form is malformed");
  }
  return element;
}

/**
 * @param {HTMLFormElement} form
 * @param {string} name
 * @returns {HTMLInputElement}
 */
function requiredHiddenInput(form, name) {
  const input = form.elements.namedItem(name);
  if (!(input instanceof HTMLInputElement) || input.type !== "hidden") {
    throw new TypeError(`WebAuthn binding requires hidden ${name}`);
  }
  return input;
}

/** @param {unknown} error @returns {string | undefined} */
function errorName(error) {
  if (typeof error !== "object" || error === null || !("name" in error)) {
    return undefined;
  }
  return typeof error.name === "string" ? error.name : undefined;
}
