// Google Gemini REST adapter (v1beta generateContent, key in x-goog-api-key header — never in the URL).

import { GEMINI_BASE, type ModelSpec } from "../config";
import { classifyHttp, classifyThrown, makeError, ProviderError } from "../errors";
import type { CallOpts, FetchLike, Prompt, Provider, ProviderResult } from "./types";

export const SAFETY_CATEGORIES = [
  "HARM_CATEGORY_HARASSMENT",
  "HARM_CATEGORY_HATE_SPEECH",
  "HARM_CATEGORY_SEXUALLY_EXPLICIT",
  "HARM_CATEGORY_DANGEROUS_CONTENT",
  "HARM_CATEGORY_CIVIC_INTEGRITY",
];

const SAFETY_FINISH = new Set(["SAFETY", "PROHIBITED_CONTENT", "BLOCKLIST", "SPII", "RECITATION", "IMAGE_SAFETY"]);

/** Capabilities learned at runtime (a model answered 400 to JSON mode / systemInstruction). */
const learned = new Map<string, { json_schema?: boolean; system_instruction?: boolean; civic?: boolean; thinking?: boolean }>();

export function resetLearnedCapabilities() {
  learned.clear();
}

export class GeminiProvider implements Provider {
  constructor(
    private apiKey: string,
    private fetchFn: FetchLike = (u, i) => fetch(u, i),
    /** Called once per outgoing HTTP request (budgeting). */
    private onCall: () => void = () => {},
  ) {}

  buildBody(prompt: Prompt, spec: ModelSpec, opts: CallOpts) {
    const caps = { ...spec, ...(learned.get(spec.model) ?? {}) };
    const useSystem = caps.system_instruction && !!prompt.system;
    const useJson = !opts.plainText && caps.json_schema;
    const userText = useSystem || !prompt.system ? prompt.user : `${prompt.system}\n\n---\n\n${prompt.user}`;
    const generationConfig: Record<string, unknown> = {
      maxOutputTokens: opts.maxOutputTokens ?? spec.max_output_tokens,
    };
    if (spec.temperature !== undefined) generationConfig.temperature = spec.temperature;
    const th = learned.get(spec.model)?.thinking === false ? undefined : spec.thinking;
    if (th && (th.level || th.budget !== undefined)) {
      generationConfig.thinkingConfig = th.level ? { thinkingLevel: th.level } : { thinkingBudget: th.budget };
    }
    if (useJson) {
      generationConfig.responseMimeType = "application/json";
      if (prompt.schema) generationConfig.responseSchema = prompt.schema;
    }
    const cats = learned.get(spec.model)?.civic === false ? SAFETY_CATEGORIES.slice(0, 4) : SAFETY_CATEGORIES;
    const body: Record<string, unknown> = {
      contents: [{ role: "user", parts: [{ text: userText }, ...(prompt.inline ?? []).map((i) => ({ inlineData: { mimeType: i.mimeType, data: i.data } }))] }],
      generationConfig,
      safetySettings: cats.map((category) => ({ category, threshold: "BLOCK_NONE" })),
    };
    if (useSystem) body.systemInstruction = { parts: [{ text: prompt.system }] };
    return { body, useJson, useSystem };
  }

  async translate(prompt: Prompt, spec: ModelSpec, opts: CallOpts): Promise<ProviderResult> {
    const degraded: string[] = [];
    // Up to 4 capability downgrades (system / json / thinking / civic category), each a fresh request.
    for (let attempt = 0; attempt < 5; attempt++) {
      const { body, useJson, useSystem } = this.buildBody(prompt, spec, opts);
      const url = `${GEMINI_BASE}/models/${encodeURIComponent(spec.model)}:generateContent`;
      const ctrl = new AbortController();
      let timedOut = false;
      const timer = setTimeout(() => {
        timedOut = true;
        ctrl.abort();
      }, opts.timeoutMs);
      const t0 = Date.now();
      let res: Response;
      let text: string;
      try {
        this.onCall();
        res = await this.fetchFn(url, {
          method: "POST",
          headers: { "content-type": "application/json", "x-goog-api-key": this.apiKey },
          body: JSON.stringify(body),
          signal: ctrl.signal,
        });
        text = await res.text();
      } catch (e) {
        throw new ProviderError(classifyThrown(e, timedOut));
      } finally {
        clearTimeout(timer);
      }
      const latency_ms = Date.now() - t0;

      if (!res.ok) {
        if (this.negotiate(res.status, text, spec, useSystem, useJson, degraded)) continue;
        throw new ProviderError(classifyHttp(res.status, text));
      }

      let data: any;
      try {
        data = JSON.parse(text);
      } catch {
        throw new ProviderError(makeError("bad_output", "non-JSON HTTP body", res.status));
      }
      const block = data?.promptFeedback?.blockReason;
      if (block) throw new ProviderError(makeError("safety_block", `prompt blocked: ${block}`, 200, String(block)));
      const cand = data?.candidates?.[0];
      const finish = String(cand?.finishReason ?? "");
      if (SAFETY_FINISH.has(finish)) throw new ProviderError(makeError("safety_block", `finishReason ${finish}`, 200, finish));
      const out = (cand?.content?.parts ?? [])
        .filter((p: any) => !p?.thought && typeof p?.text === "string")
        .map((p: any) => p.text)
        .join("");
      const usage = {
        input_tokens: Number(data?.usageMetadata?.promptTokenCount ?? 0),
        output_tokens: Number(data?.usageMetadata?.candidatesTokenCount ?? 0),
      };
      if (finish === "MAX_TOKENS") {
        const e = makeError("bad_output", `finishReason MAX_TOKENS (${usage.output_tokens} tokens)`, 200, "truncated");
        throw new ProviderError(e);
      }
      if (!out.trim()) throw new ProviderError(makeError("bad_output", `empty output, finishReason ${finish || "none"}`, 200, "empty"));
      return { text: out, usage, finish_reason: finish, latency_ms, degraded };
    }
    throw new ProviderError(makeError("unknown", "capability negotiation failed"));
  }

  /** A 400 naming a capability the model lacks: remember it and say "try again" (true). */
  private negotiate(status: number, text: string, spec: ModelSpec, useSystem: boolean, useJson: boolean, degraded: string[]): boolean {
    if (status !== 400) return false;
    const lower = text.toLowerCase();
    const cur = learned.get(spec.model) ?? {};
    if (useSystem && /developer instruction|system.?instruction|system_instruction/.test(lower)) {
      learned.set(spec.model, { ...cur, system_instruction: false });
      degraded.push("no_system_instruction");
      return true;
    }
    if (useJson && /json mode|response_mime_type|responsemimetype|response_schema|responseschema|mime type/.test(lower)) {
      learned.set(spec.model, { ...cur, json_schema: false });
      degraded.push("no_json_mode");
      return true;
    }
    if (spec.thinking && cur.thinking !== false && /thinking[ _]?(config|level|budget)/.test(lower)) {
      learned.set(spec.model, { ...cur, thinking: false });
      degraded.push("no_thinking_config");
      return true;
    }
    if (/civic_integrity|harm_category|safety_settings|safetysetting/.test(lower) && cur.civic !== false) {
      learned.set(spec.model, { ...cur, civic: false });
      degraded.push("no_civic_category");
      return true;
    }
    return false;
  }

  /**
   * streamGenerateContent?alt=sse, plain text. [onText] gets each new piece (thought parts skipped). Two timers:
   * [firstTokenTimeoutMs] until the first piece (a model that has not started by then is skipped by the router),
   * then [timeoutMs] for the whole answer. Errors before the first piece are classified like [translate]'s.
   */
  async stream(prompt: Prompt, spec: ModelSpec, opts: CallOpts & { firstTokenTimeoutMs?: number }, onText: (piece: string) => void): Promise<ProviderResult> {
    const degraded: string[] = [];
    for (let attempt = 0; attempt < 5; attempt++) {
      const { body, useJson, useSystem } = this.buildBody(prompt, spec, { ...opts, plainText: true });
      const url = `${GEMINI_BASE}/models/${encodeURIComponent(spec.model)}:streamGenerateContent?alt=sse`;
      const ctrl = new AbortController();
      let timedOut = false;
      let gotFirst = false;
      const firstMs = Math.min(opts.firstTokenTimeoutMs ?? opts.timeoutMs, opts.timeoutMs);
      let timer = setTimeout(() => {
        timedOut = true;
        ctrl.abort();
      }, firstMs);
      const t0 = Date.now();
      let res: Response;
      try {
        this.onCall();
        res = await this.fetchFn(url, {
          method: "POST",
          headers: { "content-type": "application/json", "x-goog-api-key": this.apiKey },
          body: JSON.stringify(body),
          signal: ctrl.signal,
        });
      } catch (e) {
        clearTimeout(timer);
        throw new ProviderError(classifyThrown(e, timedOut));
      }
      if (!res.ok) {
        let text = "";
        try {
          text = await res.text();
        } catch {
          /* body lost */
        }
        clearTimeout(timer);
        if (this.negotiate(res.status, text, spec, useSystem, useJson, degraded)) continue;
        throw new ProviderError(classifyHttp(res.status, text));
      }
      let out = "";
      let finish = "";
      const usage = { input_tokens: 0, output_tokens: 0 };
      const handle = (data: any) => {
        const block = data?.promptFeedback?.blockReason;
        if (block) throw new ProviderError(makeError("safety_block", `prompt blocked: ${block}`, 200, String(block)));
        const cand = data?.candidates?.[0];
        if (cand?.finishReason) finish = String(cand.finishReason);
        if (SAFETY_FINISH.has(finish)) throw new ProviderError(makeError("safety_block", `finishReason ${finish}`, 200, finish));
        const piece = (cand?.content?.parts ?? [])
          .filter((p: any) => !p?.thought && typeof p?.text === "string")
          .map((p: any) => p.text)
          .join("");
        if (data?.usageMetadata) {
          usage.input_tokens = Number(data.usageMetadata.promptTokenCount ?? usage.input_tokens);
          usage.output_tokens = Number(data.usageMetadata.candidatesTokenCount ?? usage.output_tokens);
        }
        if (piece) {
          if (!gotFirst) {
            gotFirst = true;
            clearTimeout(timer);
            const left = Math.max(1000, opts.timeoutMs - (Date.now() - t0));
            timer = setTimeout(() => {
              timedOut = true;
              ctrl.abort();
            }, left);
          }
          out += piece;
          onText(piece);
        }
      };
      try {
        await readSse(res, (payload) => {
          let data: any;
          try {
            data = JSON.parse(payload);
          } catch {
            return; // a keep-alive or a broken line
          }
          if (data?.error) throw new ProviderError(classifyHttp(Number(data.error.code) || 500, JSON.stringify(data)));
          handle(data);
        });
      } catch (e) {
        if (e instanceof ProviderError) throw e;
        throw new ProviderError(classifyThrown(e, timedOut));
      } finally {
        clearTimeout(timer);
      }
      const latency_ms = Date.now() - t0;
      if (finish === "MAX_TOKENS") throw new ProviderError(makeError("bad_output", `finishReason MAX_TOKENS (${usage.output_tokens} tokens)`, 200, "truncated"));
      if (!out.trim()) throw new ProviderError(makeError("bad_output", `empty output, finishReason ${finish || "none"}`, 200, "empty"));
      return { text: out, usage, finish_reason: finish, latency_ms, degraded };
    }
    throw new ProviderError(makeError("unknown", "capability negotiation failed"));
  }
}

/** Reads a server-sent-events body and calls [onData] with each event's data (multi-line data joined). */
export async function readSse(res: Response, onData: (data: string) => void): Promise<void> {
  if (!res.body) {
    const all = await res.text();
    for (const ev of all.split(/\r?\n\r?\n/)) emit(ev);
    return;
  }
  const reader = res.body.getReader();
  const dec = new TextDecoder();
  let buf = "";
  function emit(ev: string) {
    const lines = ev.split(/\r?\n/).filter((l) => l.startsWith("data:")).map((l) => l.slice(5).replace(/^ /, ""));
    if (lines.length) onData(lines.join("\n"));
  }
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    buf += dec.decode(value, { stream: true });
    let m: RegExpExecArray | null;
    while ((m = /\r?\n\r?\n/.exec(buf))) {
      const ev = buf.slice(0, m.index);
      buf = buf.slice(m.index + m[0].length);
      emit(ev);
    }
  }
  buf += dec.decode();
  if (buf.trim()) emit(buf);
}

/** Validate a key cheaply (lists one model; costs no generation quota). */
export async function validateGeminiKey(apiKey: string, fetchFn: FetchLike = (u, i) => fetch(u, i)) {
  try {
    const res = await fetchFn(`${GEMINI_BASE}/models?pageSize=1`, { headers: { "x-goog-api-key": apiKey } });
    if (res.ok) return null;
    return classifyHttp(res.status, await res.text());
  } catch (e) {
    return classifyThrown(e, false);
  }
}
