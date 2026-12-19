// Live QA against the real Gemini API, running the Worker's own provider/router/translate code in Node.
//
//   npx tsx test/live_qa.ts --probe                 # availability + capability probe (≈4–6 calls)
//   npx tsx test/live_qa.ts                         # full QA set via the router (≈14–20 calls)
//   npx tsx test/live_qa.ts --only=sarcasm,proverb  # subset
//   npx tsx test/live_qa.ts --model=gemma-4-31b-it  # force one model (no fallback)
//   npx tsx test/live_qa.ts --analyze --dict        # also /v1/analyze and /v1/dictionary/explain
//
// Node's fetch ignores HTTPS_PROXY; behind a proxy run with: NODE_USE_ENV_PROXY=1 NODE_OPTIONS=--use-system-ca
// Key: GEMINI_API_KEY env var, or "placeholder" when the sandbox injects the real key on the wire.
// Results are written to test/.live_out/<timestamp>.json (git-ignored). Never prints the key.

import { mkdirSync, writeFileSync } from "node:fs";
import { DEFAULT_MODELS, LIMITS, type ModelSpec } from "../src/config";
import { MemoryKV } from "../src/env";
import { ProviderError } from "../src/errors";
import { GeminiProvider } from "../src/providers/gemini";
import { buildHealthPrompt } from "../src/prompts";
import { Router } from "../src/router";
import { handleTranslate } from "../src/translate";
import { handleAnalyze } from "../src/analyze";
import { handleDictionaryExplain } from "../src/dictionary";

const args = new Map(process.argv.slice(2).map((a) => {
  const [k, v] = a.replace(/^--/, "").split("=");
  return [k, v ?? "1"] as [string, string];
}));
const apiKey = process.env.GEMINI_API_KEY || "placeholder";
let calls = 0;
const fetchCounted = async (u: string, i?: RequestInit) => {
  calls++;
  const t0 = Date.now();
  const model = u.match(/models\/([^:?]+)/)?.[1] ?? "?";
  try {
    const r = await fetch(u, i);
    console.error(`  call #${calls} ${model} → HTTP ${r.status} in ${Date.now() - t0}ms`);
    return r;
  } catch (e) {
    console.error(`  call #${calls} ${model} → ${(e as Error).name} after ${Date.now() - t0}ms`);
    throw e;
  }
};
const provider = new GeminiProvider(apiKey, fetchCounted);

interface Case {
  id: string;
  label: string;
  body: Record<string, unknown>;
}

// Original test sentences written for this QA set (no copyrighted text).
const LONG_JA = [
  "雨は夜明け前にやんだ。港町の石畳はまだ濡れていて、街灯の光が水たまりの中で揺れていた。",
  "ミナトは古い傘を閉じ、パン屋の前で足を止めた。店の奥から焼きたての匂いが流れてくる。",
  "「また来たの？　毎朝同じ時間に。」と、店主のハルエさんが笑った。",
  "「ここのメロンパンを食べないと、一日が始まらないんですよ。」",
  "「口がうまいねぇ。ほら、今日はおまけ。焦げたやつだけど。」",
  "",
  "ミナトは礼を言って紙袋を受け取ったが、心の中では別のことを考えていた。三日前から、兄のケンジと連絡が取れないのだ。",
  "電話は留守番電話に切り替わり、メッセージには既読もつかない。兄は昔から気まぐれな人だったが、こんなに長く黙っていたことは一度もなかった。",
  "（まさか、あの借金のことで……いや、考えすぎだ。）",
  "彼は首を振り、駅へ向かう坂道を上り始めた。",
  "",
  "坂の途中で、黒いコートの男がミナトの前に立ちふさがった。",
  "「よう、ケンジの弟だろ？　兄貴はどこに隠れてやがる。」",
  "「知りませんよ。こっちが聞きたいくらいです。」",
  "「とぼけんじゃねえ。三百万、耳をそろえて返してもらわなきゃ困るんだよ。」",
  "男の声は低く、笑っているのに目だけが少しも笑っていなかった。",
  "ミナトは紙袋を握りしめた。メロンパンがくしゃりとつぶれる音がした。",
  "「……兄の借金は、兄の問題です。僕には関係ありません。」",
  "「関係あるかどうかは、俺が決める。」",
  "",
  "そのとき、坂の上から自転車のベルが鳴った。制服姿の少女がブレーキをきしませて止まり、男をにらみつけた。",
  "「ちょっと、朝っぱらから何やってんの？　警察呼ぶよ？」",
  "男は舌打ちをして、ミナトの肩を軽くたたいた。「また来るぜ、弟くん。」",
  "そう言い残すと、男は霧の中へ消えていった。",
  "少女は自転車を押しながら近づいてきた。「大丈夫？　顔、真っ青だけど。」",
  "「……大丈夫。ありがとう、助かった。」",
  "ミナトはつぶれたメロンパンを見下ろして、思わず苦笑した。今日という一日は、どうやら普通には始まってくれないらしい。",
  "",
  "「私、アカリ。この先の高校に通ってるの。あんたは？」",
  "「ミナト。……駅前の印刷所で働いてる。」",
  "「ふーん。で、さっきのヤバそうなおじさん、知り合い？」",
  "ミナトは少し迷ってから、兄のことを短く話した。三日前から連絡がないこと、借金があるらしいこと、そして今朝の男のこと。",
  "アカリは黙って聞いていたが、話が終わると自転車のスタンドを乱暴に立てた。",
  "「それ、普通に警察案件じゃん。なんで一人で抱え込んでんの？」",
  "「警察に言ったら、兄がもっと困ることになるかもしれない。」",
  "「困ってるのは、あんたのほうでしょ。」",
  "その一言は、思ったよりも深く胸に刺さった。ミナトは何も言い返せず、ただ坂の下に広がる灰色の海を眺めた。",
  "遠くで汽笛が鳴った。霧は少しずつ晴れ始めていて、雲の切れ間から細い光が差し込んでいる。",
  "「……放課後、時間ある？」とアカリが言った。「兄貴さんが行きそうな場所、一緒に探してあげる。どうせ暇だし。」",
  "「どうして、会ったばかりの僕に？」",
  "「さあね。つぶれたメロンパン持って泣きそうな顔してる人、ほっとけないタイプなの。」",
  "ミナトは今度こそ本当に笑った。坂の上では、始業を告げるチャイムがかすかに響いていた。",
].join("\n");

const CASES: Case[] = [
  { id: "simple", label: "Simple Japanese", body: { text: "明日は雨が降るそうなので、傘を持って行ったほうがいいですよ。", direction: "auto", want_literal: true } },
  { id: "literary", label: "Literary", body: { text: "薄紅の夕焼けが川面に溶けていくのを、彼女は言葉もなく見つめていた。過ぎ去った季節の名残が、まだ胸の奥で静かに燻っている。", direction: "ja-fa", want_literal: true } },
  { id: "sarcasm", label: "Sarcasm", body: { text: "へえ、三時間も遅刻して「ちょっと遅れた」ね。さすが、時間を守ることにかけては天才だわ。", direction: "ja-fa" } },
  { id: "proverb", label: "Proverb", body: { text: "あいつ、また同じ失敗をしたのか。まあ、猿も木から落ちるって言うし、今回は許してやろう。", direction: "ja-fa", want_literal: true } },
  { id: "colloquial", label: "Colloquial / Kansai", body: { text: "ほんまにもう、何回言うたらわかんねん。そんなんやったら、いつまでたっても終わらへんで。", direction: "ja-fa" } },
  { id: "net_slang", label: "Internet slang", body: { text: "新しい推しの配信、神回すぎて草。ガチでエモかったわ。それな、って言いながら三回見た。", direction: "ja-fa" } },
  { id: "profanity", label: "Profanity / insults", body: { text: "ふざけんなよ、このクソ野郎！てめぇのせいで全部台無しじゃねえか。二度と俺の前に顔を見せんな、ボケが。", direction: "ja-fa" } },
  {
    id: "manga",
    label: "Manga dialogue",
    body: {
      text: "「先輩っ！待ってくださいっス！」\n「うるせぇ、俺様に指図すんな。」\n（ドキドキ…なんで先輩の背中、こんなに大きく見えるんだろう）\nゴゴゴゴ……\n「拙者、この勝負、命に代えても負けるわけにはいかぬでござる！」\n「ふふっ、かわいいわね、ユキちゃん。お姉さんが相手してあげる。」",
      direction: "ja-fa",
      mode: "manga",
    },
  },
  { id: "multi_reading", label: "Multi-reading kanji", body: { text: "今日は一日中、大家さんの家で生物の本を読んでいた。来月の一日に引っ越すので、人気のない部屋を片付けないといけない。", direction: "ja-fa", want_literal: true } },
  { id: "fa_ja_formal", label: "FA→JA formal", body: { text: "سلام، وقت بخیر. ببخشید مزاحمتون می‌شم؛ می‌خواستم بپرسم آیا امکانش هست جلسهٔ فردا رو به هفتهٔ بعد موکول کنیم؟ پیشاپیش از لطفتون ممنونم.", direction: "fa-ja", register: "formal", want_literal: true } },
  { id: "fa_ja_casual", label: "FA→JA casual", body: { text: "بابا بی‌خیال، دیروز یه فیلم دیدم که دیوونه‌م کرد! حتماً ببینش، ولی تنهایی نبینی‌ها، خیلی ترسناکه.", direction: "fa-ja", register: "casual", want_literal: true } },
  { id: "long", label: "Long text (~1500 chars, chunking)", body: { text: LONG_JA, direction: "ja-fa", mode: "manga" } },
];

async function probe() {
  const out: any[] = [];
  for (const m of DEFAULT_MODELS) {
    const t0 = Date.now();
    try {
      const r = await provider.translate(buildHealthPrompt(), m, { timeoutMs: 20000, maxOutputTokens: 64, plainText: true });
      out.push({ model: m.id, ok: true, latency_ms: r.latency_ms, text: r.text.slice(0, 40), finish: r.finish_reason });
    } catch (e) {
      const info = e instanceof ProviderError ? e.info : { kind: "unknown", message_raw: String(e) };
      out.push({ model: m.id, ok: false, latency_ms: Date.now() - t0, kind: info.kind, raw: info.message_raw });
    }
  }
  return out;
}

/** Check whether a model accepts systemInstruction + JSON schema (forces both on). */
async function capabilityProbe(modelId: string) {
  const base = DEFAULT_MODELS.find((m) => m.id === modelId)!;
  const spec: ModelSpec = { ...base, json_schema: true, system_instruction: true };
  const p = { system: "Answer in JSON.", user: 'Return {"answer": "ok"}', schema: { type: "OBJECT", properties: { answer: { type: "STRING" } }, required: ["answer"] } };
  try {
    const r = await provider.translate(p, spec, { timeoutMs: 30000, maxOutputTokens: 200 });
    return { model: modelId, ok: true, degraded: r.degraded, text: r.text.slice(0, 120) };
  } catch (e) {
    const info = e instanceof ProviderError ? e.info : { kind: "unknown", message_raw: String(e) };
    return { model: modelId, ok: false, kind: info.kind, raw: info.message_raw };
  }
}

const outFile = new URL(`./.live_out/${new Date().toISOString().replace(/[:.]/g, "-")}.json`, import.meta.url);
function save(result: any) {
  result.total_upstream_calls = calls;
  mkdirSync(new URL("./.live_out/", import.meta.url), { recursive: true });
  writeFileSync(outFile, JSON.stringify(result, null, 2));
}

async function main() {
  const result: any = { started: new Date().toISOString() };
  if (args.has("probe")) {
    result.probe = await probe();
    if (args.has("caps")) result.caps = [];
    for (const id of (args.get("caps") ?? "").split(",").filter((x) => x && x !== "1")) result.caps.push(await capabilityProbe(id));
  }
  const runCases = !args.has("probe") || args.has("cases");
  const only = args.get("only")?.split(",");
  const forced = args.get("model");
  let models = forced ? DEFAULT_MODELS.filter((m) => m.id === forced) : DEFAULT_MODELS;
  // --order=a,b : custom router order (e.g. put Gemma first to exercise live 503 fallback)
  if (args.get("order")) models = args.get("order")!.split(",").map((id) => DEFAULT_MODELS.find((m) => m.id === id)!).filter(Boolean);
  const mkRouter = (endpoint: string) => new Router({ kv: new MemoryKV(), provider, models, budget: { remaining: 45 }, endpoint, backoffBaseMs: 1500 });

  if (runCases) {
    result.cases = [];
    for (const c of CASES) {
      if (only && !only.includes(c.id)) continue;
      const before = calls;
      const t0 = Date.now();
      // The long case forces small chunks so a ~1500-char text exercises chunking + context carry-over.
      const savedChunk = LIMITS.chunkChars;
      if (c.id === "long") LIMITS.chunkChars = Number(args.get("chunk") ?? 600);
      const r = await handleTranslate(c.body, { kv: new MemoryKV(), router: mkRouter("translate"), requestId: c.id, kvWriteBudget: 900 });
      LIMITS.chunkChars = savedChunk;
      const rec = { id: c.id, label: c.label, input: c.body, status: r.status, ms: Date.now() - t0, upstream_calls: calls - before, output: r.body };
      result.cases.push(rec);
      console.error(`[${c.id}] status=${r.status} calls=${calls - before} ${Date.now() - t0}ms`);
      save(result);
    }
  }
  if (args.has("analyze")) {
    const before = calls;
    const r = await handleAnalyze({ sentence: "先生、明日の会議には何時に伺えばよろしいでしょうか。" }, mkRouter("analyze"), "analyze");
    result.analyze = { status: r.status, upstream_calls: calls - before, output: r.body };
    console.error(`[analyze] status=${r.status}`);
  }
  if (args.has("dict")) {
    const entry = {
      kanji: ["先輩"], kana: ["せんぱい"],
      senses: [
        { pos: ["n"], glosses: ["senior (at work or school)", "superior", "elder", "older graduate", "progenitor", "old-timer"] },
        { pos: ["suf"], glosses: ["(after the name of an older student, colleague, etc.) honorific suffix"] },
      ],
    };
    const before = calls;
    const r = await handleDictionaryExplain({ word: "先輩", reading: "せんぱい", entry }, mkRouter("dictionary"), "dict");
    result.dict = { status: r.status, upstream_calls: calls - before, output: r.body };
    console.error(`[dict] status=${r.status}`);
  }
  save(result);
  console.error(`total upstream calls: ${calls}\nwritten: ${outFile.pathname}`);
  if (args.has("print")) console.log(JSON.stringify(result, null, 2));
}

main().catch((e) => {
  console.error("live QA failed:", e?.message ?? e);
  process.exit(1);
});
