import { MemoryKV, type Env, type ExecCtx } from "../src/env";
import { resetLearnedCapabilities } from "../src/providers/gemini";
import { resetCooldowns } from "../src/router";
import { resetStatsBuffer } from "../src/stats";
import { resetHealthCache } from "../src/health";
import { resetAuthThrottle } from "../src/auth";
import { resetUsageMemory } from "../src/usage";

export function resetAll() {
  resetLearnedCapabilities();
  resetCooldowns();
  resetStatsBuffer();
  resetHealthCache();
  resetAuthThrottle();
  resetUsageMemory();
}

export function geminiBody(payload: unknown, finishReason = "STOP") {
  return {
    candidates: [{ content: { role: "model", parts: [{ text: typeof payload === "string" ? payload : JSON.stringify(payload) }] }, finishReason }],
    usageMetadata: { promptTokenCount: 10, candidatesTokenCount: 20 },
  };
}

export function jsonResponse(obj: unknown, status = 200) {
  return new Response(JSON.stringify(obj), { status, headers: { "content-type": "application/json" } });
}

export function googleError(status: number, message: string, gstatus = "ERROR", extra = "") {
  return new Response(`{"error":{"code":${status},"message":${JSON.stringify(message)},"status":"${gstatus}"${extra}}}`, { status });
}

export interface Captured {
  url: string;
  headers: Record<string, string>;
  body: any;
}

/** A fake Google endpoint driven by a handler; records every request. */
export function fakeGoogle(handler: (model: string, body: any, n: number) => Response | Promise<Response>) {
  const calls: Captured[] = [];
  const fetchFn = async (url: string, init?: RequestInit) => {
    const headers: Record<string, string> = {};
    new Headers(init?.headers).forEach((v, k) => (headers[k] = v));
    const body = init?.body ? JSON.parse(String(init.body)) : null;
    calls.push({ url, headers, body });
    if (url.includes("/models?")) return jsonResponse({ models: [{ name: "models/x" }] });
    const model = url.match(/models\/([^:]+):/)?.[1] ?? "";
    return handler(decodeURIComponent(model), body, calls.length);
  };
  return { fetchFn, calls };
}

export function makeEnv(kv = new MemoryKV()): Env & { CN_KV: MemoryKV } {
  return { CN_KV: kv, SETUP_CODE: "test-setup-code-123", STATS_FLUSH_MS: "0" };
}

export const ctx: ExecCtx & { pending: Promise<unknown>[] } = {
  pending: [],
  waitUntil(p) {
    this.pending.push(p);
  },
};

export function userText(body: any): string {
  return (body?.contents?.[0]?.parts?.[0]?.text ?? "") as string;
}

/** Extract SOURCE block from a translate prompt. */
export function sourceOf(body: any): string {
  const m = userText(body).match(/<<<SOURCE\n([\s\S]*?)\nSOURCE>>>/);
  return m ? m[1] : "";
}

export const noSleep = async () => {};
