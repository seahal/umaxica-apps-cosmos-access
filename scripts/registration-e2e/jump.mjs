// The runner bundles this launcher against the sibling Jump checkout.
import { createApp } from "jump-app";
import { JoseOutboundSigner } from "jump-signer";
import { createServer } from "node:http";
import { get } from "node:https";
import { readFileSync } from "node:fs";
import { generateKeyPair, exportJWK } from "jump-jose";

const ca = readFileSync(process.argv[2]);
const jump = "https://jump.umaxica.net";
const auth = "https://auth.umaxica.app";
const base = "https://www.umaxica.app";
const issuers = new Set([auth, base]);
const registry = Object.fromEntries([[auth, base], [base, auth]].map(([iss, dst]) => [
  iss, { iss, jwks_uri: `${iss}/.well-known/jwks.json`, allowed_dst_internal: [dst] },
]));
const { privateKey, publicKey } = await generateKeyPair("PS256", { modulusLength: 3072 });
const kid = "local-registration-jump";
const publicJwk = { ...(await exportJWK(publicKey)), kid, alg: "PS256", use: "sig" };
const app = createApp({
  config: { serviceOrigin: jump },
  registry,
  jumpJwks: { keys: [publicJwk] },
  signer: new JoseOutboundSigner(privateKey, kid),
  fetchJwks: async ({ jwks_uri: uri }) => {
    const url = new URL(uri);
    if (!issuers.has(url.origin) || url.href !== `${url.origin}/.well-known/jwks.json`) {
      throw new Error("Unknown local issuer");
    }
    return new Promise((resolve, reject) => {
      get({ host: "127.0.0.1", port: 3292, servername: url.hostname,
        path: url.pathname, headers: { host: url.hostname }, ca, timeout: 800 }, (response) => {
        let body = "";
        if (response.statusCode !== 200) {
          response.resume();
          reject(new Error("Local issuer JWKS unavailable"));
          return;
        }
        response.setEncoding("utf8");
        response.on("data", (part) => {
          body += part;
          if (body.length > 32768) response.destroy(new Error("Oversized JWKS"));
        });
        response.on("error", reject);
        response.on("end", () => {
          try { resolve(JSON.parse(body)); } catch (error) { reject(error); }
        });
      }).on("timeout", function timeout() { this.destroy(new Error("Local issuer JWKS timeout")); })
        .on("error", reject);
    });
  },
});

createServer(async (request, response) => {
  if (request.headers.host !== "jump.umaxica.net" || !request.url?.startsWith("/") ||
      request.url.startsWith("//")) {
    response.writeHead(421).end();
    return;
  }
  try {
    const result = await app.fetch(new Request(jump + request.url, {
      method: request.method, headers: request.headers,
    }));
    response.writeHead(result.status, Object.fromEntries(result.headers));
    response.end(Buffer.from(await result.arrayBuffer()));
  } catch {
    response.writeHead(502).end();
  }
}).listen(3294, "127.0.0.1", () => console.log("Registration Jump ready"));
