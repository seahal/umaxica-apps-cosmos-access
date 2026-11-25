const guard = document.querySelector("script[data-auth-ceremony-history-guard]");

if (!(guard instanceof HTMLScriptElement)) {
  throw new TypeError("Auth ceremony history guard data is missing");
}

const { endpoint, snapshot, reference, refusal } = guard.dataset;

if (!endpoint || refusal === undefined) {
  throw new TypeError("Auth ceremony history guard data is incomplete");
}

const concealMain = () => {
  const main = document.querySelector("main");

  if (main) {
    main.inert = true;
    main.hidden = true;
  }

  return main;
};

let revision = 0;

window.addEventListener("pagehide", () => {
  revision += 1;
  concealMain();
});

window.addEventListener("pageshow", (event) => {
  if (event.persisted) {
    void checkRestoredPage();
  }
});

async function checkRestoredPage() {
  const check = ++revision;
  const main = concealMain();
  if (!main) {
    return;
  }

  // Some pages have no live authentication snapshot (for example settings enrollment).
  // They remain usable on the first load and must be refused if restored from history.
  const valid = snapshot ? await snapshotStillLive(snapshot) : false;

  if (check !== revision) {
    return;
  }

  if (!valid) {
    main.textContent = refusal;
    main.setAttribute("role", "alert");
  }

  main.hidden = false;
  main.inert = false;
}

/** @param {string} marker */
async function snapshotStillLive(marker) {
  const headers = { "X-Cosmos-Ceremony-History": marker };
  if (reference) {
    headers["X-Cosmos-Ceremony-Reference"] = reference;
  }

  try {
    const response = await fetch(new URL(endpoint, window.location.origin).pathname, {
      method: "HEAD",
      credentials: "same-origin",
      cache: "no-store",
      redirect: "error",
      headers,
    });
    return response.status === 204;
  } catch {
    // A network failure refuses the restored page just like an expired snapshot.
    return false;
  }
}
