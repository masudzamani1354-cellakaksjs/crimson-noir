import { beforeEach, describe, expect, it } from "vitest";
import { cleanFa, faLineProblem, validateBatchAnswer } from "../src/dict_batch";
import { resetOidcCache } from "../src/gh_oidc";
import { handleRequest } from "../src/index";
import { ctx, fakeGoogle, geminiBody, jsonResponse, makeEnv, noSleep, resetAll, userText } from "./helpers";

beforeEach(resetAll);
const BASE = "https://api.test";

async function call(env: any, fetchFn: any, path: string, body: unknown, token?: string) {
  const headers: Record<string, string> = { "content-type": "application/json" };
  if (token) headers["x-cn-token"] = token;
  const res = await handleRequest(new Request(BASE + path, { method: "POST", headers, body: JSON.stringify(body) }), env, ctx, { fetchFn, sleep: noSleep });
  await Promise.all(ctx.pending.splice(0));
  return { status: res.status, body: (await res.json()) as any };
}
async function setup(env: any, fetchFn: any) {
  const r = await call(env, fetchFn, "/v1/setup", { setup_code: "test-setup-code-123", gemini_key: "AIza" + "x".repeat(35) });
  return r.body.access_token as string;
}

const ENTRIES = [
  { id: 1467640, w: "猫", r: "ねこ", senses: [{ pos: ["n"], misc: [], gloss: ["cat (esp. the domestic cat, Felis catus)"] }, { pos: ["n"], misc: ["col"], gloss: ["shamisen"] }, { pos: ["n"], misc: ["col"], gloss: ["geisha"] }] },
  { id: 1358280, w: "食べる", r: "たべる", senses: [{ pos: ["v1", "vt"], misc: [], gloss: ["to eat"] }, { pos: ["v1", "vt"], misc: [], gloss: ["to live on (e.g. a salary)", "to live off"] }] },
  { id: 1000001, w: "ＣＤ", r: "シーディー", senses: [{ pos: ["n"], misc: ["abbr"], gloss: ["CD", "compact disc"] }] },
];

describe("/v1/dictionary/batch", () => {
  it("returns validated Persian lines per sense and rejects entries with a wrong sense count", async () => {
    const env = makeEnv();
    let prompt = "";
    const g = fakeGoogle((_m, body) => {
      prompt = userText(body) + JSON.stringify(body.systemInstruction ?? "");
      return jsonResponse(geminiBody({
        items: [
          { id: 1467640, fa: ["گربه (به‌ویژه گربهٔ خانگی)", "شامیسن", "گیشا"] },
          { id: 1358280, fa: ["خوردن"] }, // one sense missing → rejected
          { id: 1000001, fa: ["CD، لوح فشرده"] },
          { id: 999, fa: ["ساختگی"] }, // not asked → ignored
        ],
      }));
    });
    const token = await setup(env, g.fetchFn);
    expect((await call(env, g.fetchFn, "/v1/dictionary/batch", { entries: ENTRIES })).status).toBe(401);
    const r = await call(env, g.fetchFn, "/v1/dictionary/batch", { entries: ENTRIES }, token);
    expect(r.status).toBe(200);
    expect(r.body.items).toEqual([
      { id: 1467640, fa: ["گربه (به‌ویژه گربهٔ خانگی)", "شامیسن", "گیشا"] },
      { id: 1000001, fa: ["CD، لوح فشرده"] },
    ]);
    expect(r.body.rejected).toEqual([{ id: 1358280, why: "senses 1/2" }]);
    expect(prompt).toContain("#1358280 | 食べる (たべる) | 2 senses");
    expect(prompt).toContain("2. [v1,vt] to live on (e.g. a salary); to live off");
    expect(prompt).toMatch(/Never censor/);
  });

  it("refuses empty, oversized or duplicate batches without calling the model", async () => {
    const env = makeEnv();
    const g = fakeGoogle(() => jsonResponse(geminiBody({ items: [] })));
    const token = await setup(env, g.fetchFn);
    const n = g.calls.length;
    expect((await call(env, g.fetchFn, "/v1/dictionary/batch", { entries: [] }, token)).status).toBe(400);
    expect((await call(env, g.fetchFn, "/v1/dictionary/batch", { entries: [ENTRIES[0], ENTRIES[0]] }, token)).status).toBe(400);
    const many = Array.from({ length: 101 }, (_, i) => ({ ...ENTRIES[0], id: i + 1 }));
    expect((await call(env, g.fetchFn, "/v1/dictionary/batch", { entries: many }, token)).status).toBe(400);
    expect(g.calls.length).toBe(n);
  });
});

describe("dictionary batch validator", () => {
  it("cleans Persian lines", () => {
    expect(cleanFa("1. كتاب های من.")).toBe("کتاب‌های من");
    expect(cleanFa("  مُعَلِّم  ")).toBe("معلم");
  });
  it("flags empty lines, missing Persian and Latin leftovers", () => {
    expect(faLineProblem("", ["cat"])).toBe("empty");
    expect(faLineProblem("cat", ["cat"])).toBeNull(); // a term repeated from the English (e.g. CD) is fine
    expect(faLineProblem("dog", ["cat"])).toBe("no_persian");
    expect(faLineProblem("گربه cat-like", ["cat"])).toBe("latin:cat-like");
    expect(faLineProblem("DNA، دی‌ان‌ای", ["DNA", "deoxyribonucleic acid"])).toBeNull();
  });
  it("keeps sense order and reports missing entries", () => {
    const v = validateBatchAnswer(ENTRIES as any, { items: [{ id: 1358280, fa: ["خوردن", "گذران کردن با، زندگی کردن از"] }] });
    expect(v.items).toEqual([{ id: 1358280, fa: ["خوردن", "گذران کردن با، زندگی کردن از"] }]);
    expect(v.problems.map((p) => p.id).sort()).toEqual([1000001, 1467640]);
  });
});

describe("GitHub Actions OIDC on /v1/dictionary/batch", () => {
  const enc = (o: unknown) => btoa(JSON.stringify(o)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
  async function keyPair() {
    const kp = (await crypto.subtle.generateKey({ name: "RSASSA-PKCS1-v1_5", modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]), hash: "SHA-256" }, true, ["sign", "verify"])) as CryptoKeyPair;
    const jwk = (await crypto.subtle.exportKey("jwk", kp.publicKey)) as JsonWebKey;
    return { kp, jwk: { ...jwk, kid: "k1" } };
  }
  async function sign(kp: CryptoKeyPair, claims: Record<string, unknown>) {
    const h = enc({ alg: "RS256", kid: "k1", typ: "JWT" });
    const p = enc(claims);
    const sig = new Uint8Array(await crypto.subtle.sign("RSASSA-PKCS1-v1_5", kp.privateKey, new TextEncoder().encode(`${h}.${p}`)));
    return `${h}.${p}.${btoa(String.fromCharCode(...sig)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "")}`;
  }
  const good = () => ({
    iss: "https://token.actions.githubusercontent.com",
    aud: "crimson-noir-dict-fa",
    repository: "masudzamani1354-cellakaksjs/crimson-noir",
    job_workflow_ref: "masudzamani1354-cellakaksjs/crimson-noir/.github/workflows/dict-fa.yml@refs/heads/main",
    exp: Math.floor(Date.now() / 1000) + 300,
    nbf: Math.floor(Date.now() / 1000) - 5,
  });

  it("accepts this repo's dict-fa workflow token, only on the batch route; refuses others", async () => {
    resetOidcCache();
    const { kp, jwk } = await keyPair();
    const env = makeEnv();
    const g = fakeGoogle(() => jsonResponse(geminiBody({ items: [{ id: 1000001, fa: ["لوح فشرده"] }] })));
    const fetchFn = async (url: string, init?: RequestInit) =>
      url.startsWith("https://token.actions.githubusercontent.com/") ? jsonResponse({ keys: [jwk] }) : g.fetchFn(url, init);
    await setup(env, fetchFn);
    const post = async (path: string, jwt: string, body: unknown = { entries: [ENTRIES[2]] }) => {
      const res = await handleRequest(new Request(BASE + path, { method: "POST", headers: { "content-type": "application/json", authorization: `Bearer ${jwt}` }, body: JSON.stringify(body) }), env, ctx, { fetchFn, sleep: noSleep });
      await Promise.all(ctx.pending.splice(0));
      return { status: res.status, body: (await res.json()) as any };
    };
    const ok = await post("/v1/dictionary/batch", await sign(kp, good()));
    expect(ok.status).toBe(200);
    expect(ok.body.items).toEqual([{ id: 1000001, fa: ["لوح فشرده"] }]);
    // same token on any other route: the app token is still required
    expect((await post("/v1/translate", await sign(kp, good()), { text: "猫", direction: "ja-fa" })).status).toBe(401);
    for (const bad of [
      { ...good(), repository: "someone/else" },
      { ...good(), job_workflow_ref: "masudzamani1354-cellakaksjs/crimson-noir/.github/workflows/build-apk.yml@refs/heads/main" },
      { ...good(), aud: "other" },
      { ...good(), exp: Math.floor(Date.now() / 1000) - 600 },
    ]) {
      const r = await post("/v1/dictionary/batch", await sign(kp, bad));
      expect(r.status).toBe(401);
    }
    const other = await keyPair(); // signed by a key GitHub did not publish
    expect((await post("/v1/dictionary/batch", await sign(other.kp, good()))).status).toBe(401);
  });
});

describe("separators inside a sense", () => {
  it("normalises ; ؛ and Latin commas between Persian equivalents to «، »", () => {
    expect(cleanFa("او; وی")).toBe("او، وی");
    expect(cleanFa("مهم؛ باارزش؛ جدی")).toBe("مهم، باارزش، جدی");
    expect(cleanFa("مادر, مامان")).toBe("مادر، مامان");
  });
});
