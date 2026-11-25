import { createServer, request as forwardRequest } from "node:http";

import { expect, test as base } from "playwright/test";

import { orgRailsOrigin, railsOrigin } from "./settings";

const turnstileScript = "https://challenges.cloudflare.com/turnstile/v0/api.js";
const localTurnstileApi = `
  function addImplicitResponses() {
    document.querySelectorAll(".cf-turnstile").forEach((widget) => {
      const input = document.createElement("input");
      input.type = "hidden";
      input.name = "cf-turnstile-response";
      input.value = "e2e-turnstile";
      widget.append(input);
    });
  }
  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", addImplicitResponses, { once: true });
  } else {
    addImplicitResponses();
  }
  window.turnstile = {
    render(_container, options) {
      window.setTimeout(() => options.callback("e2e-turnstile"), 0);
      return "e2e-widget";
    },
    execute() {},
    remove() {},
  };
`;

const localOrigin = new URL(railsOrigin);
const localOrigins = new Set([railsOrigin, orgRailsOrigin]);

function isLocalTarget(target: URL) {
  return localOrigins.has(target.origin) && !target.username && !target.password;
}

function isPasskeyHandoffStop(
  method: string | undefined,
  target: URL,
  fetchMode: string | string[] | undefined,
  fetchDestination: string | string[] | undefined,
) {
  const query = [...target.searchParams.entries()];
  return (
    method === "GET" &&
    localOrigins.has(target.origin) &&
    !target.username &&
    !target.password &&
    target.pathname === "/sign/oidc/handoff" &&
    (query.length === 0 ||
      (query.length === 1 && query[0]?.[0] === "ri" && query[0]?.[1] === "jp")) &&
    fetchMode === "navigate" &&
    fetchDestination === "document"
  );
}

function isSettingsPasskeyCompletionRedirect(
  status: number,
  requestMethod: string | undefined,
  requestUrl: string | undefined,
  location: URL | null,
) {
  if (
    status !== 303 ||
    requestMethod !== "POST" ||
    !requestUrl ||
    new URL(requestUrl).pathname !== "/verification/registration/passkey" ||
    location?.origin !== "https://www.umaxica.app" ||
    location.pathname !== "/identity/passkey_enrollment/completion"
  ) {
    return false;
  }

  const resultRef = location.searchParams.get("result_ref");
  return (
    [...location.searchParams.keys()].length === 1 &&
    typeof resultRef === "string" &&
    /^[0-9a-f]{64}$/u.test(resultRef)
  );
}

function isStepUpPasskeyCompletionRedirect(
  status: number,
  requestMethod: string | undefined,
  requestUrl: string | undefined,
  location: URL | null,
) {
  if (
    status !== 303 ||
    requestMethod !== "POST" ||
    !requestUrl ||
    new URL(requestUrl).pathname !== "/verification/passkey"
  ) {
    return false;
  }

  const requestOrigin = new URL(requestUrl).origin;
  const visaOrigin =
    requestOrigin === railsOrigin
      ? "https://visa.umaxica.app"
      : requestOrigin === orgRailsOrigin
        ? "https://visa.umaxica.org"
        : null;
  const transactionId = location?.searchParams.get("transaction_id");
  return (
    visaOrigin !== null &&
    location?.origin === visaOrigin &&
    location.pathname === "/verification/completion" &&
    [...location.searchParams.keys()].length === 1 &&
    typeof transactionId === "string" &&
    /^[A-Za-z0-9_-]{21}$/u.test(transactionId)
  );
}

// Keep browser-generated Fetch Metadata by forwarding the original HTTP request.
function createLocalBrowserProxy(stopAtPasskeyHandoff: boolean) {
  const proxy = createServer((incoming, outgoing) => {
    const target = URL.parse(incoming.url ?? "");
    if (!target || !isLocalTarget(target)) {
      outgoing.writeHead(403).end();
      return;
    }
    if (
      stopAtPasskeyHandoff &&
      isPasskeyHandoffStop(
        incoming.method,
        target,
        incoming.headers["sec-fetch-mode"],
        incoming.headers["sec-fetch-dest"],
      )
    ) {
      outgoing.writeHead(204, { "Cache-Control": "private, no-store" }).end();
      return;
    }

    const upstream = forwardRequest(
      {
        hostname: "127.0.0.1",
        port: localOrigin.port,
        path: target.pathname + target.search,
        method: incoming.method,
        headers: { ...incoming.headers, host: target.host },
      },
      (response) => {
        const status = response.statusCode ?? 502;
        const { headers } = response;
        const { location } = headers;
        const redirect = location && URL.parse(location, target);
        if (
          status >= 300 &&
          status < 400 &&
          location &&
          (!redirect ||
            (!isLocalTarget(redirect) &&
              !isSettingsPasskeyCompletionRedirect(
                status,
                incoming.method,
                incoming.url,
                redirect,
              ) &&
              !isStepUpPasskeyCompletionRedirect(status, incoming.method, incoming.url, redirect)))
        ) {
          response.resume();
          outgoing.writeHead(403).end();
          return;
        }
        outgoing.writeHead(status, headers);
        response.pipe(outgoing);
      },
    );
    upstream.on("error", () => outgoing.destroy());
    incoming.pipe(upstream);
  });
  proxy.on("connect", (_, socket) => socket.destroy());
  proxy.on("upgrade", (_, socket) => socket.destroy());
  return proxy;
}

// This journey allows same-origin Rails redirects and one explicit local Turnstile substitute.
// Every other browser origin stays blocked; response bodies are always fetched from Rails.
type AuthFlowOptions = {
  stopAtPasskeyHandoff: boolean;
};

export const test = base.extend<AuthFlowOptions>({
  stopAtPasskeyHandoff: [false, { option: true }],
  proxy: async ({ browserName, stopAtPasskeyHandoff }, use) => {
    void browserName;
    const proxy = createLocalBrowserProxy(stopAtPasskeyHandoff);
    try {
      await new Promise<void>((resolve, reject) => {
        proxy.once("error", reject);
        proxy.listen(0, "127.0.0.1", resolve);
      });
      const address = proxy.address();
      if (!address || typeof address === "string") {
        throw new Error("Missing local proxy address");
      }
      await use({
        server: `http://127.0.0.1:${address.port}`,
        bypass: "<-loopback>",
      });
    } finally {
      proxy.closeAllConnections();
      proxy.close();
    }
  },
  context: async ({ context }, use) => {
    const violations: string[] = [];
    context.on("page", (page) => {
      page.on("pageerror", (error) => violations.push(`Browser JavaScript error: ${error.name}`));
    });
    await context.route("**/*", async (route) => {
      const request = route.request();
      const requestedUrl = new URL(request.url());
      if ([turnstileScript, `${turnstileScript}?render=explicit`].includes(request.url())) {
        await route.fulfill({
          status: 200,
          contentType: "application/javascript",
          body: localTurnstileApi,
        });
        return;
      }
      if (!localOrigins.has(requestedUrl.origin)) {
        violations.push(`Blocked browser origin: ${requestedUrl.origin}`);
        await route.abort("blockedbyclient");
        return;
      }

      await route.continue();
    });
    context.on("response", (response) => {
      const request = response.request();
      const requestedUrl = new URL(request.url());
      if (!localOrigins.has(requestedUrl.origin)) {
        return;
      }
      const status = response.status();
      const expectedPhaseRefusal =
        request.method() === "GET" &&
        ["/sign/in/email/new", "/sign/up/email/new"].includes(requestedUrl.pathname) &&
        (status === 409 || (requestedUrl.pathname === "/sign/in/email/new" && status === 410));
      if (status >= 300 && status < 400) {
        const { location } = response.headers();
        const target = location ? new URL(location, request.url()) : null;
        if (
          (!target || !localOrigins.has(target.origin)) &&
          !isSettingsPasskeyCompletionRedirect(status, request.method(), request.url(), target) &&
          !isStepUpPasskeyCompletionRedirect(status, request.method(), request.url(), target)
        ) {
          violations.push(`Blocked external or missing redirect target: ${status}`);
        }
      } else if (status >= 400 && !expectedPhaseRefusal) {
        violations.push(
          `Local HTTP failure: ${status} ${request.method()} ${requestedUrl.pathname}`,
        );
      }
    });
    await context.routeWebSocket("**/*", async (socket) => {
      violations.push("Blocked browser WebSocket");
      await socket.close();
    });
    await use(context);
    expect(
      violations,
      "Browser journey must stay on the Auth origins and report only its asserted phase refusal",
    ).toEqual([]);
  },
});

export { expect } from "playwright/test";
