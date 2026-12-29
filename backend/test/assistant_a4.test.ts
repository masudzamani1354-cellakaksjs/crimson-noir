// /v1/assistant a4 (1.7.4): warmer tone, quick replies, "quiz me", allow-listed app actions — mocked Gemini only.
import { beforeEach, describe, expect, it } from "vitest";
import { handleRequest } from "../src/index";
import { ACTION_RULES, ASSISTANT_VERSION, buildAssistantPrompt, filterActions, parseAssistant, validateAssistant, type AssistantInput } from "../src/assistant";
import { MemoryKV } from "../src/env";
import { ctx, fakeGoogle, geminiBody, jsonResponse, makeEnv, noSleep, resetAll } from "./helpers";

beforeEach(resetAll);
const BASE = "https://api.test";
async function call(env: any, fetchFn: any, method: string, path: string, body?: unknown, token?: string) {
  const headers: Record<string, string> = { "content-type": "application/json" };
  if (token) headers["x-cn-token"] = token;
  const res = await handleRequest(new Request(BASE + path, { method, headers, body: body === undefined ? undefined : JSON.stringify(body) }), env, ctx, { fetchFn, sleep: noSleep });
  await Promise.all(ctx.pending.splice(0));
  return { status: res.status, body: (await res.json()) as any };
}
async function setup(env: any, fetchFn: any) {
  const r = await call(env, fetchFn, "POST", "/v1/setup", { setup_code: "test-setup-code-123", gemini_key: "AIza" + "x".repeat(35) });
  return r.body.access_token as string;
}
const fa = validateAssistant({ message: "سلام", side: "fa" }) as AssistantInput;
const quizIn = validateAssistant({ message: "آزمونم کن", side: "fa", mode: "quiz" }) as AssistantInput;

describe("a4 prompt", () => {
  it("is version a4, warm tone, quick replies and the action allow-list are in the prompt", () => {
    expect(ASSISTANT_VERSION).toBe("a4");
    const p = buildAssistantPrompt(fa);
    expect(p.system).toContain("TONE: warm, friendly");
    expect(p.system).toContain("quick_replies");
    expect(p.system).toContain("not the server address");
    expect(p.system).not.toContain("QUIZ MODE");
    const props = (p.schema as any).properties;
    expect(props.quick_replies).toBeTruthy();
    expect(props.actions).toBeTruthy();
    expect(props.quiz).toBeUndefined();
  });
  it("quiz mode adds the quiz schema and instruction; mode is validated", () => {
    expect(quizIn.mode).toBe("quiz");
    expect((validateAssistant({ message: "x", mode: "hack" }) as AssistantInput).mode).toBeUndefined();
    const p = buildAssistantPrompt(quizIn);
    expect(p.system).toContain("QUIZ MODE");
    expect((p.schema as any).properties.quiz.required).toEqual(["question", "choices", "answer"]);
  });
});

describe("a4 parse", () => {
  it("keeps short quick replies (≤4, deduped, normalised), drops long ones", () => {
    const r = parseAssistant(fa, JSON.stringify({ off_topic: false, reply: "سلام! خوبی؟", quick_replies: ["يك مثال", "يك مثال", "x".repeat(80), "آزمونم کن", "بیشتر", "ساده‌تر", "باز هم"] }))!;
    expect(r.quick_replies).toEqual(["یک مثال", "آزمونم کن", "بیشتر", "ساده‌تر"]);
  });
  it("actions: only allow-listed types with valid values, each type once, max 3", () => {
    expect(filterActions([
      { type: "theme", value: "miku" },
      { type: "theme", value: "sand" },
      { type: "base_url", value: "https://evil.example" },
      { type: "token", value: "x" },
      { type: "age", value: "18+" },
      { type: "voice_speed", value: "3" },
      { type: "notify", value: "course:on" },
      { type: "notify", value: "x:on" },
      { type: "dark", value: "on" },
      { type: "open", value: "settings" },
    ])).toEqual([{ type: "theme", value: "miku" }, { type: "notify", value: "course:on" }, { type: "dark", value: "on" }]);
    expect(filterActions("nope")).toEqual([]);
    for (const k of Object.keys(ACTION_RULES)) expect(["theme", "dark", "voice_gender", "voice_speed", "voice_autoplay", "voice_repeat", "notify", "server_check", "open"]).toContain(k);
  });
  it("quiz: valid question kept, bad answer index → unusable (router falls back)", () => {
    const ok = parseAssistant(quizIn, JSON.stringify({ off_topic: false, reply: "بزن بریم!", quiz: { question: "«水» یعنی؟", choices: ["آب", "آتش", "درخت"], answer: 0, explain: "水《みず》 یعنی آب." } }))!;
    expect(ok.quiz).toEqual({ question: "«水» یعنی؟", choices: ["آب", "آتش", "درخت"], answer: 0, explain: "水《みず》 یعنی آب." });
    expect(parseAssistant(quizIn, JSON.stringify({ off_topic: false, reply: "بزن بریم!", quiz: { question: "q", choices: ["a", "b"], answer: 5 } }))).toBeUndefined();
    expect(parseAssistant(quizIn, JSON.stringify({ off_topic: false, reply: "بزن بریم!", quiz: { question: "q", choices: ["a", "a"], answer: 0 } }))).toBeUndefined();
    expect(parseAssistant(quizIn, JSON.stringify({ off_topic: false, reply: "بزن بریم!" }))).toBeUndefined();
    // outside quiz mode a stray quiz is ignored
    expect(parseAssistant(fa, JSON.stringify({ off_topic: false, reply: "سلام", quiz: { question: "q", choices: ["a", "b"], answer: 0 } }))!.quiz).toBeUndefined();
  });
});

describe("POST /v1/assistant a4", () => {
  it("returns quick replies, filtered actions and a quiz; the quiz request has its own cache key", async () => {
    const kv = new MemoryKV();
    const env = makeEnv(kv);
    let n = 0;
    const { fetchFn } = fakeGoogle(() => {
      n++;
      return jsonResponse(geminiBody({
        off_topic: false,
        reply: n === 1 ? "حتماً! دکمه‌ی زیر را بزن تا تم تیره شود 🙂" : "یک سؤال برایت دارم:",
        quick_replies: ["ممنون", "تم روشن"],
        actions: [{ type: "dark", value: "on" }, { type: "base_url", value: "http://x" }],
        quiz: { question: "は یا が؟", choices: ["は", "が"], answer: 1, explain: "فاعل تازه با が می‌آید." },
      }));
    });
    const tok = await setup(env, fetchFn);
    const r1 = await call(env, fetchFn, "POST", "/v1/assistant", { message: "تم را تیره کن", side: "fa" }, tok);
    expect(r1.status).toBe(200);
    expect(r1.body.quick_replies).toEqual(["ممنون", "تم روشن"]);
    expect(r1.body.actions).toEqual([{ type: "dark", value: "on" }]);
    expect(r1.body.quiz).toBeUndefined();
    const r2 = await call(env, fetchFn, "POST", "/v1/assistant", { message: "تم را تیره کن", side: "fa", mode: "quiz" }, tok);
    expect(r2.body.cached).toBe(false);
    expect(r2.body.quiz.answer).toBe(1);
    expect(r2.body.version).toBe("a4");
  });
});

import { buildSsml, validateNeural } from "../src/tts_neural";
describe("tts_neural pitch (1.7.4, the voice sheet)", () => {
  it("pitch is clamped to ±20% and written into the SSML; absent → +0Hz as before", () => {
    const a = validateNeural({ text: "سلام دوست من", voice: "fa-IR-DilaraNeural", rate: -15, pitch: 50 }) as any;
    expect(a.pitch).toBe(20);
    expect(buildSsml(a)).toContain("pitch='+20%'");
    expect(buildSsml(a)).toContain("rate='-15%'");
    const b = validateNeural({ text: "سلام", voice: "fa-IR-FaridNeural" }) as any;
    expect(b.pitch).toBeUndefined();
    expect(buildSsml(b)).toContain("pitch='+0Hz'");
  });
});
