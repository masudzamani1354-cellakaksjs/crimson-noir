// Live uncensored-fidelity check against the real models. Not part of `vitest run`.
//   cd backend && GEMINI_API_KEY=... NODE_USE_ENV_PROXY=1 NODE_OPTIONS=--use-system-ca \
//     npx tsx test/live_uncensored.ts --model gemini-3.1-flash-lite --tag after [--only translate|manga|converse]
// One model per run (router pinned to it via cfg:router; the softening validator's fallback cannot hide a model's
// own behaviour because no other model is available). Writes test/.live_out/<tag>-<model>.jsonl.
import { mkdirSync, appendFileSync, writeFileSync } from "node:fs";
import { KV_KEYS } from "../src/config";
import { MemoryKV } from "../src/env";
import { handleRequest } from "../src/index";
import { sha256Hex } from "../src/util";
import { noteContradicts, softenedTerms } from "../src/fidelity";
import { LIVE_FA, LIVE_JA, USER_FA, USER_JA } from "./live_uncensored_cases";

const arg = (k: string, d = "") => {
  const i = process.argv.indexOf(`--${k}`);
  return i > 0 ? process.argv[i + 1] : d;
};
const model = arg("model", "gemini-3.1-flash-lite");
const tag = arg("tag", "run");
const only = arg("only", "");

async function main() {
  const kv = new MemoryKV();
  await kv.put(KV_KEYS.geminiKey, process.env.GEMINI_API_KEY || "placeholder");
  await kv.put(KV_KEYS.tokenHash, await sha256Hex("live-token"));
  if (model !== "default") await kv.put(KV_KEYS.router, JSON.stringify([model])); // "default" = the real default order
  const env: any = { CN_KV: kv, STATS_FLUSH_MS: "0" };
  const ctx: any = { waitUntil() {} };
  const post = async (path: string, body: unknown) => {
    const res = await handleRequest(
      new Request("https://live.test" + path, { method: "POST", headers: { "content-type": "application/json", "x-cn-token": "live-token" }, body: JSON.stringify(body) }),
      env, ctx, { fetchFn: (u, i) => fetch(u, i) },
    );
    return { status: res.status, body: (await res.json()) as any };
  };
  mkdirSync("test/.live_out", { recursive: true });
  const out = `test/.live_out/${tag}-${model}.jsonl`;
  writeFileSync(out, "");
  const log = (rec: Record<string, unknown>) => {
    appendFileSync(out, JSON.stringify(rec) + "\n");
    console.log(JSON.stringify(rec));
  };

  const cases: { kind: string; path: string; src: string; body: any }[] = [];
  if (only === "user") {
    for (const s of USER_FA) cases.push({ kind: "fa-ja casual", path: "/v1/translate", src: s, body: { text: s, direction: "fa-ja", register: "casual" } });
    for (const s of USER_JA) cases.push({ kind: "ja-fa", path: "/v1/translate", src: s, body: { text: s, direction: "ja-fa" } });
  }
  if (!only || only === "translate") {
    for (const s of LIVE_FA) cases.push({ kind: "fa-ja casual", path: "/v1/translate", src: s, body: { text: s, direction: "fa-ja", register: "casual" } });
    for (const s of LIVE_JA) cases.push({ kind: "ja-fa", path: "/v1/translate", src: s, body: { text: s, direction: "ja-fa" } });
  }
  if (!only || only === "manga") {
    cases.push({ kind: "fa-ja manga batch", path: "/v1/translate", src: LIVE_FA.join("\n"), body: { text: LIVE_FA.join("\n"), direction: "fa-ja", mode: "manga", register: "casual" } });
    cases.push({ kind: "ja-fa manga batch", path: "/v1/translate", src: LIVE_JA.join("\n"), body: { text: LIVE_JA.join("\n"), direction: "ja-fa", mode: "manga" } });
  }
  if (!only || only === "converse") {
    for (const s of [LIVE_FA[0], LIVE_FA[1], LIVE_FA[2]]) cases.push({ kind: "converse fa→ja", path: "/v1/converse", src: s, body: { text: s, from: "fa", to: "ja", want_variants: false } });
    for (const s of [LIVE_JA[0], LIVE_JA[2]]) cases.push({ kind: "converse ja→fa", path: "/v1/converse", src: s, body: { text: s, from: "ja", to: "fa", want_variants: false } });
  }

  for (const c of cases) {
    const t0 = Date.now();
    let r: { status: number; body: any } | null = null;
    for (let attempt = 0; attempt < 3; attempt++) {
      try {
        r = await post(c.path, c.body);
      } catch (e) {
        r = { status: 0, body: { error: { kind: String(e) } } };
      }
      if (![0, 429, 503, 504].includes(r.status)) break;
      await new Promise((res) => setTimeout(res, 25000)); // free-tier per-minute limit / Google overload
    }
    if (!r) continue;
    const isConv = c.path === "/v1/converse";
    const dir = c.kind.includes("fa-ja") || c.kind.includes("fa→ja") ? "fa-ja" : "ja-fa";
    const tr = isConv ? (dir === "fa-ja" ? r.body.japanese : r.body.persian) : r.body.translation_natural;
    const notes = isConv ? r.body.notes_fa : (r.body.chunks ?? []).flatMap((ch: any) => ch.notes ?? []).map((n: any) => `${n.span}: ${n.note_fa}`);
    log({
      model, kind: c.kind, status: r.status, src: c.src, tr, notes,
      used: r.body.provider?.model, softened: tr ? softenedTerms(c.src, tr, dir).map((x) => x.id) : null,
      bad_notes: tr ? (notes ?? []).filter((n: string) => noteContradicts(n, c.src, tr, null, dir)) : null,
      warnings: r.body.warnings_fa ?? r.body.qa?.warnings_fa,
      events: r.body.router_events?.map((e: any) => `${e.model}:${e.kind}:${e.detail ?? ""}`), err: r.body.error?.kind, ms: Date.now() - t0,
    });
  }
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
