// Live check of reading choice with the real model (≤ 10 calls). Not part of `vitest run`.
//   cd app && CN_GOLDEN_DUMP=/tmp/golden_queries.json flutter test test/romaji_golden_test.dart
//   cd backend && NODE_USE_ENV_PROXY=1 NODE_OPTIONS=--use-system-ca npx tsx test/live_readings.ts /tmp/golden_queries.json
// Key: GEMINI_API_KEY, or "placeholder" when the sandbox injects the key on the wire.
import { readFileSync } from "node:fs";
import { KV_KEYS } from "../src/config";
import { MemoryKV } from "../src/env";
import { handleRequest } from "../src/index";
import { sha256Hex } from "../src/util";

const MAX_CALLS = 10;
let calls = 0;
const fetchCounted = async (u: string, i?: RequestInit) => {
  if (u.includes(":generateContent")) {
    if (++calls > MAX_CALLS) throw new Error("call budget exceeded");
  }
  return fetch(u, i);
};

async function main() {
  const items: any[] = JSON.parse(readFileSync(process.argv[2], "utf8"));
  const kv = new MemoryKV();
  await kv.put(KV_KEYS.geminiKey, process.env.GEMINI_API_KEY || "placeholder");
  await kv.put(KV_KEYS.tokenHash, await sha256Hex("live-token"));
  const env: any = { CN_KV: kv, STATS_FLUSH_MS: "0" };
  const ctx: any = { waitUntil() {} };
  const post = async (path: string, body: unknown) => {
    const res = await handleRequest(
      new Request("https://live.test" + path, { method: "POST", headers: { "content-type": "application/json", "x-cn-token": "live-token" }, body: JSON.stringify(body) }),
      env,
      ctx,
      { fetchFn: fetchCounted as any },
    );
    return { status: res.status, body: (await res.json()) as any };
  };

  const correct = new Map<string, string[]>();
  for (const it of items) for (const q of it.queries) correct.set(q.id, q.correct);
  let right = 0, total = 0, unresolved = 0, unscorable = 0;
  const wrong: string[] = [];
  const t0 = Date.now();
  for (let i = 0; i < items.length; i += 20) {
    const batch = items.slice(i, i + 20).map((it) => ({ sentence: it.sentence, queries: it.queries.map(({ correct: _c, ...q }: any) => q) }));
    const r = await post("/v1/readings", { items: batch, want_gloss_fa: false });
    if (r.status !== 200) {
      console.log("readings failed", r.status, JSON.stringify(r.body).slice(0, 300));
      continue;
    }
    console.log(`batch ${i / 20 + 1}: model ${r.body.provider?.model}, rejected ${JSON.stringify(r.body.rejected)}`);
    for (const a of r.body.results) {
      const ok = correct.get(a.id) ?? [];
      if (!ok.length) { unscorable++; continue; }
      total++;
      if (a.reading === null) unresolved++;
      else if (ok.includes(a.reading)) right++;
      else wrong.push(`${a.id} chose ${a.reading} (correct ${ok.join("/")}) — ${a.reason_fa}`);
    }
  }
  // one translation carrying reading queries (no extra call) + Persian glosses
  const s = "冷蔵庫の生物は早く食べてね。";
  const tr = await post("/v1/translate", {
    text: s,
    direction: "ja-fa",
    want_gloss_fa: true,
    reading_queries: [{ id: "t1", sentence: s, surface: "生物", candidates: [
      { reading: "せいぶつ", romaji: "seibutsu", glosses: ["living thing", "organism", "biology"] },
      { reading: "なまもの", romaji: "namamono", glosses: ["raw food", "uncooked food", "perishables"] },
    ] }],
  });
  console.log("translate:", tr.status, tr.body.translation_natural, JSON.stringify(tr.body.readings), "model", tr.body.provider?.model);
  console.log(`\nLIVE reading choice: ${right}/${total} correct (${((100 * right) / Math.max(1, total)).toFixed(1)}%), unresolved ${unresolved}, unscorable ${unscorable}; model calls ${calls}; ${((Date.now() - t0) / 1000).toFixed(0)} s`);
  for (const w of wrong) console.log("WRONG", w);
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
