// GitHub Actions OIDC for the offline pre-translation job (workflow dict-fa.yml → POST /v1/dictionary/batch).
//
// The workflow has no secret: it asks GitHub for a short-lived OIDC ID token (permissions: id-token: write) with
// audience OIDC_AUDIENCE and sends it as "Authorization: Bearer <jwt>". The Worker checks the RS256 signature
// against GitHub's published keys and that the token was minted for THIS repository's dict-fa.yml workflow.
// It is accepted on /v1/dictionary/batch only; every other route still needs the app's X-CN-Token.

import type { FetchLike } from "./providers/types";

export const OIDC_ISSUER = "https://token.actions.githubusercontent.com";
export const OIDC_AUDIENCE = "crimson-noir-dict-fa";
export const OIDC_REPOSITORY = "masudzamani1354-cellakaksjs/crimson-noir";
export const OIDC_WORKFLOW = `${OIDC_REPOSITORY}/.github/workflows/dict-fa.yml@`;
const JWKS_URL = `${OIDC_ISSUER}/.well-known/jwks`;
const JWKS_TTL_MS = 3600_000;

let jwksCache: { at: number; keys: JsonWebKey[] } | null = null;
export function resetOidcCache() {
  jwksCache = null;
}

function b64urlBytes(s: string): Uint8Array<ArrayBuffer> {
  const b64 = s.replace(/-/g, "+").replace(/_/g, "/") + "===".slice((s.length + 3) % 4);
  const bin = atob(b64);
  const out = new Uint8Array(new ArrayBuffer(bin.length));
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}
function b64urlJson(s: string): any {
  return JSON.parse(new TextDecoder().decode(b64urlBytes(s)));
}

async function jwks(fetchFn: FetchLike, force = false): Promise<JsonWebKey[]> {
  if (!force && jwksCache && Date.now() - jwksCache.at < JWKS_TTL_MS) return jwksCache.keys;
  const r = await fetchFn(JWKS_URL, { headers: { accept: "application/json" } });
  if (!r.ok) throw new Error(`jwks ${r.status}`);
  const j = (await r.json()) as { keys?: JsonWebKey[] };
  jwksCache = { at: Date.now(), keys: j.keys ?? [] };
  return jwksCache.keys;
}

/** Returns null when [jwt] is a valid GitHub Actions OIDC token of this repo's dict-fa workflow, else the reason. */
export async function verifyGithubOidc(jwt: string, fetchFn: FetchLike, now = Date.now()): Promise<string | null> {
  const parts = jwt.split(".");
  if (parts.length !== 3) return "malformed";
  let header: any, claims: any;
  try {
    header = b64urlJson(parts[0]);
    claims = b64urlJson(parts[1]);
  } catch {
    return "malformed";
  }
  if (header?.alg !== "RS256" || typeof header?.kid !== "string") return "alg";
  let keys = await jwks(fetchFn).catch(() => [] as JsonWebKey[]);
  let jwk = keys.find((k: any) => k.kid === header.kid);
  if (!jwk) {
    keys = await jwks(fetchFn, true).catch(() => [] as JsonWebKey[]); // key rotation
    jwk = keys.find((k: any) => k.kid === header.kid);
  }
  if (!jwk) return "unknown_key";
  const key = await crypto.subtle.importKey("jwk", { kty: jwk.kty, n: jwk.n, e: jwk.e, alg: "RS256", ext: true }, { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["verify"]);
  const ok = await crypto.subtle.verify("RSASSA-PKCS1-v1_5", key, b64urlBytes(parts[2]), new TextEncoder().encode(`${parts[0]}.${parts[1]}`));
  if (!ok) return "signature";
  const t = Math.floor(now / 1000);
  if (claims.iss !== OIDC_ISSUER) return "issuer";
  const aud = Array.isArray(claims.aud) ? claims.aud : [claims.aud];
  if (!aud.includes(OIDC_AUDIENCE)) return "audience";
  if (typeof claims.exp !== "number" || claims.exp < t - 30) return "expired";
  if (typeof claims.nbf === "number" && claims.nbf > t + 60) return "not_yet_valid";
  if (claims.repository !== OIDC_REPOSITORY) return "repository";
  if (typeof claims.job_workflow_ref !== "string" || !claims.job_workflow_ref.startsWith(OIDC_WORKFLOW)) return "workflow";
  return null;
}
