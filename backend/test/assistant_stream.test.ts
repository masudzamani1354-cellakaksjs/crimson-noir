// /v1/assistant a5 (1.7.7): streaming answers (SSE), the user's on-device memory notes, "remember" suggestions —
// mocked Gemini only (never the real API). Time-to-first-token is measured against a fake stream with delays.
import { beforeEach, describe, expect, it } from "vitest";
import { handleRequest } from "../src/index";
import {
  assistantCacheKey,
  buildAssistantPrompt,
  memoryOf,
  parseAssistant,
  parseAssistantStream,
  StreamFilter,
  STREAM_MARKERS,
  validateAssistant,
  type AssistantInput,
} from "../src/assistant";
import { ctx, fakeGoogle, googleError, makeEnv, noSleep, resetAll } from "./helpers";

beforeEach(resetAll);
const BASE = "https://api.test";
const v = (b: Record<string, unknown>) => validateAssistant({ side: "fa", ...b }) as AssistantInput;

/** A Gemini SSE body that sends [pieces] at the given delays (ms from the start). */
function sseGemini(pieces: { t: string; at: number }[], finish = "STOP"): Response {
  const enc = new TextEncoder();
  const stream = new ReadableStream<Uint8Array>({
    async start(c) {
      const t0 = Date.now();
      for (const [i, p] of pieces.entries()) {
        const wait = p.at - (Date.now() - t0);
        if (wait > 0) await new Promise((r) => setTimeout(r, wait));
        const last = i === pieces.length - 1;
        const data = { candidates: [{ content: { role: "model", parts: [{ text: p.t }] }, ...(last ? { finishReason: finish } : {}) }], ...(last ? { usageMetadata: { promptTokenCount: 10, candidatesTokenCount: 20 } } : {}) };
        c.enqueue(enc.encode(`data: ${JSON.stringify(data)}\r\n\r\n`));
      }
      c.close();
    },
  });
  return new Response(stream, { status: 200, headers: { "content-type": "text/event-stream" } });
}

async function setup(env: any, fetchFn: any) {
  const res = await handleRequest(new Request(BASE + "/v1/setup", { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ setup_code: "test-setup-code-123", gemini_key: "AIza" + "x".repeat(35) }) }), env, ctx, { fetchFn, sleep: noSleep });
  await Promise.all(ctx.pending.splice(0));
  return ((await res.json()) as any).access_token as string;
}

interface Ev { event: string; data: any; at: number }
/** Posts and reads the event stream as it arrives, stamping each event with its arrival time. */
async function streamCall(env: any, fetchFn: any, body: unknown, token: string) {
  const t0 = Date.now();
  const res = await handleRequest(new Request(BASE + "/v1/assistant", { method: "POST", headers: { "content-type": "application/json", "x-cn-token": token }, body: JSON.stringify(body) }), env, ctx, { fetchFn, sleep: noSleep });
  const headersAt = Date.now() - t0;
  const events: Ev[] = [];
  if (!(res.headers.get("content-type") ?? "").startsWith("text/event-stream")) {
    return { res, headersAt, events, json: (await res.json()) as any };
  }
  const reader = res.body!.getReader();
  const dec = new TextDecoder();
  let buf = "";
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    buf += dec.decode(value, { stream: true });
    let i: number;
    while ((i = buf.indexOf("\n\n")) >= 0) {
      const raw = buf.slice(0, i);
      buf = buf.slice(i + 2);
      const event = /^event: (.*)$/m.exec(raw)?.[1] ?? "message";
      const data = JSON.parse(/^data: (.*)$/m.exec(raw)?.[1] ?? "null");
      events.push({ event, data, at: Date.now() - t0 });
    }
  }
  await Promise.all(ctx.pending.splice(0));
  return { res, headersAt, events, json: null as any };
}

const META = `${STREAM_MARKERS.meta}\n{"words":[{"text":"私","reading":"わたし"}],"quick_replies":["یک مثال دیگر"],"remember":["اسمم مسعود است","x"],"actions":[{"type":"theme","value":"miku"},{"type":"token","value":"x"}]}`;

describe("StreamFilter", () => {
  it("passes the answer text, holds a tail that may become <<<META>>>, never shows the META line", () => {
    const f = new StreamFilter();
    let shown = "";
    for (const p of ["\n\nسلام مسعود", "! این ", "جمله است.\n<", "<<ME", "TA>>>\n{\"words\":[]}"]) shown += f.feed(p);
    expect(shown).toBe("سلام مسعود! این جمله است.");
    expect(shown).not.toContain("<");
  });
  it("holds an unclosed 《reading》 until it closes", () => {
    const f = new StreamFilter();
    expect(f.feed("私《わた")).toBe("私");
    expect(f.feed("し》は")).toBe("《わたし》は");
  });
  it("refusal markers show nothing; Persian letters are mapped (ي → ی, ك → ک)", () => {
    const off = new StreamFilter();
    expect(off.feed("<<<OFF_")).toBe("");
    expect(off.feed("TOPIC>>>")).toBe("");
    expect(off.feed(" more")).toBe("");
    expect(new StreamFilter().feed("يك كتاب ")).toBe("یک کتاب");
  });
});

describe("parseAssistantStream", () => {
  it("answer + META → the same answer shape as JSON (words, quick replies, filtered actions, remember)", () => {
    const r = parseAssistantStream(v({ message: "اسمم مسعود است" }), `سلام مسعود! 私《わたし》は学生《がくせい》です。\n${META}`)!;
    expect(r.reply).toBe("سلام مسعود! 私《わたし》は学生《がくせい》です。");
    expect(r.words).toEqual([{ text: "私", reading: "わたし" }]);
    expect(r.quick_replies).toEqual(["یک مثال دیگر"]);
    expect(r.actions).toEqual([{ type: "theme", value: "miku" }]);
    expect(r.remember).toEqual(["اسمم مسعود است"]); // "x" is not Persian → dropped
  });
  it("missing META keeps the answer; markers become the fixed refusals; JSON-anyway is understood", () => {
    expect(parseAssistantStream(v({ message: "a" }), "فقط جواب.")!.reply).toBe("فقط جواب.");
    expect(parseAssistantStream(v({ message: "a" }), " <<<OFF_TOPIC>>>")!.off_topic).toBe(true);
    expect(parseAssistantStream(v({ message: "a" }), "<<<SLUR>>>")!.refused).toBe("slur");
    expect(parseAssistantStream(v({ message: "a" }), '{"off_topic":false,"reply":"سلام"}')!.reply).toBe("سلام");
    expect(parseAssistantStream(v({ message: "a" }), "")).toBeUndefined();
  });
});

describe("memory notes (a5)", () => {
  it("validates: strings or {text}, trimmed, deduped, ≤160 chars, ≤30 items, newest kept; memory_off drops them", () => {
    expect(memoryOf(["  اسمم مسعود است ", { text: "N4" }, "N4", 5, "x".repeat(300)]).map((m) => m.length)).toEqual([14, 2, 160]);
    expect(memoryOf(Array.from({ length: 40 }, (_, i) => `note ${i}`)).length).toBe(30);
    expect(memoryOf(Array.from({ length: 40 }, (_, i) => `note ${i}`))[29]).toBe("note 39");
    const off = v({ message: "a", memory: ["اسمم مسعود است"], memory_off: true });
    expect(off.memory).toBeUndefined();
    expect(off.memory_off).toBe(true);
  });
  it("goes in the user part; the system prompt starts with the same static text for every request of a side", () => {
    const a = buildAssistantPrompt(v({ message: "سلام", memory: ["اسمم مسعود است", "برای JLPT N4 می‌خوانم"] }), "stream");
    const b = buildAssistantPrompt(v({ message: "دیگر", age_group: "u14", summary_update: { previous: "", turns: [{ role: "user", text: "x" }] } }), "stream");
    expect(a.user).toContain("MEMORY NOTES");
    expect(a.user).toContain("- اسمم مسعود است");
    expect(a.system).not.toContain("- اسمم مسعود است");
    expect(b.system.startsWith(a.system)).toBe(true); // age rule / summary rule come after the static part
    expect(b.system).toContain("UNDER 14");
    expect(a.schema).toBeUndefined(); // streamed: plain text, no JSON schema
    expect(a.system).toContain(STREAM_MARKERS.meta);
    const j = buildAssistantPrompt(v({ message: "سلام" }));
    expect((j.schema as any).properties.remember).toBeTruthy();
    expect(j.system).toContain("Return JSON only.");
  });
  it("is part of the cache key (and the off switch too)", async () => {
    const k1 = await assistantCacheKey(v({ message: "سلام" }));
    const k2 = await assistantCacheKey(v({ message: "سلام", memory: ["اسمم مسعود است"] }));
    const k3 = await assistantCacheKey(v({ message: "سلام", memory_off: true }));
    expect(new Set([k1, k2, k3]).size).toBe(3);
  });
  it("remember suggestions: side language only, not already in the notes, ≤2; none when memory is off", () => {
    const j = JSON.stringify({ off_topic: false, reply: "سلام", remember: ["اسمم مسعود است", "برای N4 می‌خوانم", "عاشق انیمه‌ام", "english"] });
    expect(parseAssistant(v({ message: "a", memory: ["اسمم مسعود است"] }), j)!.remember).toEqual(["برای N4 می‌خوانم", "عاشق انیمه‌ام"]);
    expect(parseAssistant(v({ message: "a", memory_off: true }), j)!.remember).toBeUndefined();
    const ja = validateAssistant({ side: "ja", message: "a" }) as AssistantInput;
    expect(parseAssistant(ja, JSON.stringify({ off_topic: false, reply: "こんにちは", remember: ["名前《なまえ》はさくら", "اسم"] }))!.remember).toEqual(["名前《なまえ》はさくら"]);
  });
});

describe("POST /v1/assistant stream (SSE)", () => {
  it("first words arrive long before the model finishes (time to first token), done carries the extras", async () => {
    const env = makeEnv();
    const g = fakeGoogle(() =>
      sseGemini([
        { t: "سلام مسعود! ", at: 30 },
        { t: "«は» موضوع جمله است.\n私《わたし》は", at: 450 },
        { t: `学生《がくせい》です。\n${META}`, at: 900 },
      ]),
    );
    const token = await setup(env, g.fetchFn);
    const r = await streamCall(env, g.fetchFn, { message: "اسمم مسعود است. فرق は و が؟", side: "fa", stream: true, memory: ["برای JLPT N4 می‌خوانم"] }, token);
    expect(r.res.status).toBe(200);
    const deltas = r.events.filter((e) => e.event === "delta");
    const done = r.events.find((e) => e.event === "done")!;
    expect(deltas.length).toBeGreaterThanOrEqual(2);
    // time to first token: the first piece is out ~30 ms after the call (generous bound), the last only at ~900 ms
    expect(r.headersAt).toBeLessThan(350);
    expect(deltas[0].at).toBeLessThan(350);
    expect(done.at).toBeGreaterThanOrEqual(850);
    expect(deltas.map((d) => d.data.t).join("")).toBe("سلام مسعود! «は» موضوع جمله است.\n私《わたし》は学生《がくせい》です。");
    expect(done.data.reply).toBe("سلام مسعود! «は» موضوع جمله است.\n私《わたし》は学生《がくせい》です。");
    expect(done.data.remember).toEqual(["اسمم مسعود است"]);
    expect(done.data.words).toEqual([{ text: "私", reading: "わたし" }]);
    expect(done.data.streamed).toBe(true);
    expect(done.data.first_token_ms).toBeGreaterThanOrEqual(0);
    // the request: streamGenerateContent with SSE, plain text (no JSON mode), memory notes in the user turn
    const call = g.calls.find((c) => c.url.includes(":streamGenerateContent"))!;
    expect(call.url).toContain("alt=sse");
    expect(call.body.generationConfig.responseMimeType).toBeUndefined();
    expect(call.body.contents[0].parts[0].text).toContain("- برای JLPT N4 می‌خوانم");
    // the answer was cached: the same question comes back at once as one delta + done (cached)
    const again = await streamCall(env, g.fetchFn, { message: "اسمم مسعود است. فرق は و が؟", side: "fa", stream: true, memory: ["برای JLPT N4 می‌خوانم"] }, token);
    expect(again.events.map((e) => e.event)).toEqual(["delta", "done"]);
    expect(again.events[1].data.cached).toBe(true);
    expect(g.calls.filter((c) => c.url.includes(":streamGenerateContent")).length).toBe(1);
  });

  it("a model that fails before its first word is skipped (next model streams)", async () => {
    const env = makeEnv();
    const g = fakeGoogle((model) => (model === "gemini-3.1-flash-lite" ? googleError(503, "overloaded", "UNAVAILABLE") : sseGemini([{ t: "سلام! ", at: 5 }, { t: `خوبی؟\n${META}`, at: 20 }])));
    const token = await setup(env, g.fetchFn);
    const r = await streamCall(env, g.fetchFn, { message: "سلام", side: "fa", stream: true }, token);
    const done = r.events.find((e) => e.event === "done")!;
    expect(done.data.reply).toBe("سلام! خوبی؟");
    expect(done.data.provider.model).not.toBe("gemini-3.1-flash-lite");
  });

  it("off topic: no delta, only done with the fixed refusal", async () => {
    const env = makeEnv();
    const g = fakeGoogle(() => sseGemini([{ t: "<<<OFF_", at: 5 }, { t: "TOPIC>>>", at: 10 }]));
    const token = await setup(env, g.fetchFn);
    const r = await streamCall(env, g.fetchFn, { message: "هوای فردا؟", side: "fa", stream: true }, token);
    expect(r.events.map((e) => e.event)).toEqual(["done"]);
    expect(r.events[0].data.off_topic).toBe(true);
  });

  it("every model out of quota before any word → the usual JSON 429 with reset_at (not a stream)", async () => {
    const env = makeEnv();
    const g = fakeGoogle(() => googleError(429, "Quota exceeded for metric: generate_content_free_tier_requests, limit: 500 per day", "RESOURCE_EXHAUSTED"));
    const token = await setup(env, g.fetchFn);
    const r = await streamCall(env, g.fetchFn, { message: "سلام", side: "fa", stream: true }, token);
    expect(r.res.status).toBe(429);
    expect(r.json.error.reset_at).toBeGreaterThan(Date.now());
  });

  it("a stream that breaks after the first words ends with an error event", async () => {
    const env = makeEnv();
    const g = fakeGoogle(() => sseGemini([{ t: "سلام! ", at: 5 }, { t: "و…", at: 10 }], "SAFETY"));
    const token = await setup(env, g.fetchFn);
    const r = await streamCall(env, g.fetchFn, { message: "سلام", side: "fa", stream: true }, token);
    expect(r.events[0].event).toBe("delta");
    expect(r.events.at(-1)!.event).toBe("error");
  });

  it("quiz mode streams as one delta + done (structured quiz from the JSON path)", async () => {
    const env = makeEnv();
    const quiz = { off_topic: false, reply: "یک سؤال:", quiz: { question: "«ありがとう» یعنی؟", choices: ["سلام", "ممنون"], answer: 1, explain: "یعنی ممنون." } };
    const g = fakeGoogle(() => new Response(JSON.stringify({ candidates: [{ content: { parts: [{ text: JSON.stringify(quiz) }] }, finishReason: "STOP" }] }), { status: 200 }));
    const token = await setup(env, g.fetchFn);
    const r = await streamCall(env, g.fetchFn, { message: "آزمونم کن", side: "fa", stream: true, mode: "quiz" }, token);
    expect(r.events.map((e) => e.event)).toEqual(["delta", "done"]);
    expect(r.events[1].data.quiz.answer).toBe(1);
  });

  it("Japanese side streams Japanese with ruby markup intact", async () => {
    const env = makeEnv();
    const g = fakeGoogle(() => sseGemini([{ t: "エザーフェは名詞《めい", at: 5 }, { t: "し》のあとの音《おと》です。\n<<<META>>>\n{\"remember\":[\"名前《なまえ》はさくら\"]}", at: 15 }]));
    const token = await setup(env, g.fetchFn);
    const r = await streamCall(env, g.fetchFn, { message: "わたしはさくら。エザーフェって？", side: "ja", stream: true }, token);
    const deltas = r.events.filter((e) => e.event === "delta").map((e) => e.data.t);
    expect(deltas[0]).toBe("エザーフェは名詞"); // the open 《 is held until it closes
    expect(deltas.join("")).toBe("エザーフェは名詞《めいし》のあとの音《おと》です。");
    expect(r.events.at(-1)!.data.remember).toEqual(["名前《なまえ》はさくら"]);
  });
});
