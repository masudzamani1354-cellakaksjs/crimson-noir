import { beforeEach, describe, expect, it } from "vitest";
import { KV_KEYS } from "../src/config";
import { MemoryKV } from "../src/env";
import { makeError } from "../src/errors";
import { flushStats, readStats, recordCall, recordRequest } from "../src/stats";
import { resetAll } from "./helpers";

beforeEach(resetAll);

describe("stats (free-plan KV write budget)", () => {
  it("coalesces many requests into one KV write per flush window", async () => {
    const kv = new MemoryKV();
    for (let i = 0; i < 20; i++) {
      recordRequest("translate");
      recordCall("gemini-3.1-flash-lite", "translate", true, undefined, { input_tokens: 5, output_tokens: 7 }, 100);
      await flushStats(kv, 60000);
    }
    expect(kv.writes).toBe(1); // first flush only; the rest are inside the 60 s window
    const s = await readStats(kv); // stored + pending
    expect(s.requests.translate).toBe(20);
    expect(s.models["gemini-3.1-flash-lite"].ok).toBe(20);
    await flushStats(kv, 60000, true);
    const stored = JSON.parse((await kv.get(KV_KEYS.stats))!);
    expect(stored.models["gemini-3.1-flash-lite"].output_tokens).toBe(140);
  });

  it("keeps only the last 30 classified errors, newest last, without user text", async () => {
    const kv = new MemoryKV();
    for (let i = 0; i < 35; i++) recordCall("gemma-4-31b-it", "translate", false, makeError("model_overloaded", `503 #${i}`, 503));
    await flushStats(kv, 0, true);
    const s = await readStats(kv);
    expect(s.last_errors).toHaveLength(30);
    expect(s.last_errors[29].message_raw).toBe("503 #34");
    expect(Object.keys(s.last_errors[0]).sort()).toEqual(["endpoint", "http_status", "kind", "message_raw", "model", "time"]);
  });
});
