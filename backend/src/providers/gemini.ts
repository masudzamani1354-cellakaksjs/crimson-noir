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
        const lower = text.toLowerCase();
        if (res.status === 400) {
          const cur = learned.get(spec.model) ?? {};
          if (useSystem && /developer instruction|system.?instruction|system_instruction/.test(lower)) {
            learned.set(spec.model, { ...cur, system_instruction: false });
            degraded.push("no_system_instruction");
            continue;
          }
          if (useJson && /json mode|response_mime_type|responsemimetype|response_schema|responseschema|mime type/.test(lower)) {
            learned.set(spec.model, { ...cur, json_schema: false });
            degraded.push("no_json_mode");
            continue;
          }
          if (spec.thinking && cur.thinking !== false && /thinking[ _]?(config|level|budget)/.test(lower)) {
            learned.set(spec.model, { ...cur, thinking: false });
            degraded.push("no_thinking_config");
            continue;
          }
          if (/civic_integrity|harm_category|safety_settings|safetysetting/.test(lower) && cur.civic !== false) {
            learned.set(spec.model, { ...cur, civic: false });
            degraded.push("no_civic_category");
            continue;
          }
        }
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
