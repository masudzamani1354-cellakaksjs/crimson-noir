// Live check of the meaning-precision rule (p6) with the real model (≤ 3 calls). Not part of `vitest run`.
//   cd backend && NODE_USE_ENV_PROXY=1 NODE_OPTIONS=--use-system-ca npx tsx test/live_meaning.ts
// Key: GEMINI_API_KEY, or "placeholder" when the sandbox injects the key on the wire.
import { KV_KEYS } from "../src/config";
import { MemoryKV } from "../src/env";
import { handleRequest } from "../src/index";
import { sha256Hex } from "../src/util";

const MAX_CALLS = 3;
let calls = 0;
const fetchCounted = async (u: string, i?: RequestInit) => {
  if (u.includes(":generateContent") && ++calls > MAX_CALLS) throw new Error("call budget exceeded");
  return fetch(u, i);
};

// JMdict glosses, exactly as the app sends them
const CANDS = [
  { reading: "せいぶつ", romaji: "seibutsu", glosses: ["living thing; organism; creature; life", "biology"] },
  { reading: "なまもの", romaji: "namamono", glosses: ["raw food; perishables"] },
];

async function main() {
  const kv = new MemoryKV();
  await kv.put(KV_KEYS.geminiKey, process.env.GEMINI_API_KEY || "placeholder");
  await kv.put(KV_KEYS.tokenHash, await sha256Hex("live-token"));
  const env: any = { CN_KV: kv, STATS_FLUSH_MS: "0" };
  const ctx: any = { waitUntil() {} };
  const post = async (path: string, body: unknown) => {
    const res = await handleRequest(
      new Request("https://live.test" + path, { method: "POST", headers: { "content-type": "application/json", "x-cn-token": "live-token" }, body: JSON.stringify(body) }),
      env, ctx, { fetchFn: fetchCounted as any },
    );
    return { status: res.status, body: (await res.json()) as any };
  };
  for (const s of ["冷蔵庫の生物を食べた。", "冷蔵庫に入っていた生物を食べた。"]) {
    const tr = await post("/v1/translate", {
      text: s, direction: "ja-fa", want_gloss_fa: true,
      reading_queries: [{ id: "t1", sentence: s, surface: "生物", candidates: CANDS }],
    });
    console.log(`\n${s}\n  status ${tr.status} model ${tr.body.provider?.model}\n  translation: ${tr.body.translation_natural}`);
    console.log("  notes:", JSON.stringify(tr.body.notes ?? []));
    console.log("  readings:", JSON.stringify(tr.body.readings));
  }
  const r = await post("/v1/readings", { items: [{ sentence: "冷蔵庫に入っていた生物を食べた。", queries: [{ id: "r1", surface: "生物", candidates: CANDS }] }], want_gloss_fa: true });
  console.log(`\n/v1/readings: status ${r.status} model ${r.body.provider?.model}\n  ${JSON.stringify(r.body.results)}`);
  console.log(`\nmodel calls: ${calls}`);
}

main().catch((e) => { console.error(e); process.exit(1); });
