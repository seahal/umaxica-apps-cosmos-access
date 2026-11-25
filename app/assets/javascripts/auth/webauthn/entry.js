// Propshaft replaces each call with a fingerprinted URL. Source imports resolve relative files.
/** @param {string} path */
const RAILS_ASSET_URL = (path) => path;

const { bindAuthPasskeyCeremonies } = /** @type {typeof import("./binding.js")} */ (
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- Propshaft resolves this exact local module.
  await import(RAILS_ASSET_URL("./binding.js"))
);

bindAuthPasskeyCeremonies(document);
