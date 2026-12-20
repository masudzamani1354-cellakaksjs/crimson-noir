// Quality comparison of the new top-tier free models vs 3.1 Flash-Lite (2026-12-19).
//   NODE_USE_ENV_PROXY=1 NODE_OPTIONS=--use-system-ca npx tsx test/quality_cascade.ts --models=gemini-4-hydrogen,gemini-3.8-flash --only=profanity,long,manga,fa_ja_casual
// One upstream call per case per model (no retries, no fallback). Never prints the key.
import { mkdirSync, writeFileSync } from "node:fs";
import { MODEL_CATALOG as DEFAULT_MODELS, LIMITS, type ModelSpec } from "../src/config";
import { MemoryKV } from "../src/env";
import { GeminiProvider } from "../src/providers/gemini";
import { Router } from "../src/router";
import { handleTranslate } from "../src/translate";
import { CASES } from "./qa_cases";

const args = new Map(process.argv.slice(2).map((a) => { const [k, v] = a.replace(/^--/, "").split("="); return [k, v ?? "1"] as [string, string]; }));
const provider = new GeminiProvider(process.env.GEMINI_API_KEY || "placeholder");
const ids = (args.get("models") ?? "gemini-4-hydrogen").split(",");
const only = (args.get("only") ?? "profanity,long,manga,fa_ja_casual").split(",");
const tag = args.get("tag") ?? "q";
const level = args.get("level"); // thinkingLevel override, e.g. low / minimal
const budget = args.get("budget");

async function runModel(id: string) {
  const base: ModelSpec = DEFAULT_MODELS.find((m) => m.id === id) ?? { id, provider: "gemini", model: id, est_limit: 20, json_schema: true, system_instruction: true, max_output_tokens: 32768 };
  const spec: ModelSpec = level ? { ...base, thinking: { level } } : budget ? { ...base, thinking: { budget: Number(budget) } } : base;
  const out: any[] = [];
  for (const c of CASES.filter((c) => only.includes(c.id))) {
    const router = new Router({ kv: new MemoryKV(), provider, models: [spec], budget: { remaining: 1 }, endpoint: "translate", triesPerModel: 1 });
    const t0 = Date.now();
    const r = await handleTranslate(c.body, { kv: new MemoryKV(), router, requestId: c.id, kvWriteBudget: 0 });
    const b: any = r.body;
    console.error(`[${id}] ${c.id} status=${r.status} ${Date.now() - t0}ms`);
    out.push({ id: c.id, thinking: spec.thinking ?? null, usage: null, status: r.status, ms: Date.now() - t0, translation: b.translation_natural ?? null, notes: b.chunks?.flatMap((x: any) => x.notes_fa) ?? [], warnings: b.qa?.warnings_fa, error: b.error ?? null, events: router.events });
  }
  return { model: id, cases: out };
}

const res = await Promise.all(ids.map(runModel));
mkdirSync(new URL("./.live_out/", import.meta.url), { recursive: true });
const f = new URL(`./.live_out/${tag}-${new Date().toISOString().replace(/[:.]/g, "-")}.json`, import.meta.url);
writeFileSync(f, JSON.stringify(res, null, 2));
console.error("saved", f.pathname);
