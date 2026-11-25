# SHA-3 for internal digests

## 2026-11-21 owner instruction

On 2026-11-21 the owner decided that this application's own hashing moves to SHA-3. It covers only digests that this application both produces and verifies itself, with no external party depending on the algorithm. Not yet investigated.

A 2026-11-21 scan found no SHA-1, MD5, MD4 or SHA-224 in `app`, `lib`, `config` or `src`. Most digests are SHA-256 (`Digest::SHA256`, `OpenSSL::Digest::SHA256`, `OpenSSL::HMAC` with `"SHA256"`). Some already use SHA-3.

### In scope

- Token, identifier and binding digests stored in the database or cookies and compared only by this application.
- HMACs whose key and verifier both live inside this application.

### Out of scope: do not change

- Algorithms fixed by a specification or shared with another party: PKCE `S256`, JWS `PS256` / `ES256` (JOSE defines no SHA-3 algorithm), WebAuthn, OIDC `at_hash` / `c_hash`, and provider or webhook signatures.
- Digests exchanged with the other cosmos or edge applications, unless every party moves together.
- Rails framework internals (`load_defaults` key generator, `signed_cookie_digest`, message verifiers).

### Steps

1. List every SHA-2 call site and classify each as in scope or out of scope, with the reason.
2. For each in-scope site that persists digests, choose a migration: rehash on next use, verify old and new during a transition window, or invalidate and reissue. Record the choice.
3. Switch to SHA3-256 (or SHA3-384 where 384 bits are used today) through one shared helper. Do not repeat the algorithm name at each call site.
4. Add a check that rejects new SHA-2 call sites in in-scope code.

Done when: every in-scope digest uses SHA-3 through the shared helper, out-of-scope exceptions are listed with reasons, and existing records still verify or are deliberately reissued.
