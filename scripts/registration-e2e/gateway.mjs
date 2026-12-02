// Dedicated local verification gateway. No destination is resolved via DNS.
import { readFileSync } from "node:fs";
import { createServer as createHttpServer, request } from "node:http";
import { createServer as createHttpsServer } from "node:https";
import { connect } from "node:net";

const [certificate, key] = process.argv.slice(2);
if (!certificate || !key) throw new Error("Provide the local TLS certificate and key");

const loopback = "127.0.0.1";
const tlsPort = 3292;
const targets = new Map([
  ["auth.umaxica.app", 3290],
  ["visa.umaxica.app", 3290],
  ["www.umaxica.app", 3291],
]);
if (process.argv[4] === "email") targets.set("jump.umaxica.net", 3294);
const tls = createHttpsServer(
  { cert: readFileSync(certificate), key: readFileSync(key) },
  (incoming, outgoing) => {
    const host = incoming.headers.host;
    const port = targets.get(host);
    if (!port || incoming.socket.servername !== host || !incoming.url?.startsWith("/")) {
      outgoing.writeHead(421).end();
      return;
    }
    const headers = { ...incoming.headers };
    delete headers.forwarded;
    delete headers["x-forwarded-host"];
    delete headers["x-forwarded-for"];
    delete headers["x-forwarded-port"];
    delete headers["x-forwarded-ssl"];
    headers["x-forwarded-proto"] = "https";
    const upstream = request({ hostname: loopback, port, method: incoming.method, path: incoming.url, headers },
      (response) => {
        outgoing.writeHead(response.statusCode ?? 502, response.headers);
        response.pipe(outgoing);
      },
    );
    upstream.setTimeout(15000, () => upstream.destroy());
    upstream.on("error", () => {
      if (!outgoing.headersSent) outgoing.writeHead(502).end();
      else outgoing.destroy();
    });
    incoming.pipe(upstream);
  },
);
const proxy = createHttpServer((_, outgoing) => outgoing.writeHead(405).end());
proxy.on("connect", (incoming, browser, head) => {
  const destination = incoming.url ?? "";
  if (!destination.endsWith(":443") || !targets.has(destination.slice(0, -4))) {
    browser.end("HTTP/1.1 403 Forbidden\r\n\r\n");
    return;
  }
  const upstream = connect(tlsPort, loopback, () => {
    browser.write("HTTP/1.1 200 Connection Established\r\n\r\n");
    if (head.length) upstream.write(head);
    browser.pipe(upstream).pipe(browser);
  });
  upstream.on("error", () => browser.destroy());
  browser.on("error", () => upstream.destroy());
  browser.on("close", () => upstream.destroy());
  upstream.on("close", () => browser.destroy());
});
tls.listen(tlsPort, loopback, () => proxy.listen(3293, loopback, () => {
  process.stdout.write("Registration gateway ready\n");
}));
