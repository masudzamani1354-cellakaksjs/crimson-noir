import { describe, expect, it } from "vitest";
import { alignLineStructure, chunkText, joinSeparator } from "../src/chunker";
import { normalizePersian } from "../src/persian";
import { parseModelJson } from "../src/jsonparse";
import { classifyHttp, classifyThrown, makeError, mostRelevant } from "../src/errors";
import { detectLanguage } from "../src/detect";
import { nextPacificMidnight, pacificDate } from "../src/util";

describe("chunker", () => {
  it("keeps short text as one chunk", () => {
    const c = chunkText("  こんにちは。\n元気？  ", 1800);
    expect(c).toEqual([{ index: 0, source: "こんにちは。\n元気？", sep_before: "" }]);
  });

  it("splits long text under the limit and reconstructs it exactly", () => {
    const para = "これはテストの文です。".repeat(30); // 330 chars
    const text = [para, para, "", para, para, para, "", para].join("\n");
    const chunks = chunkText(text, 800);
    expect(chunks.length).toBeGreaterThan(2);
    for (const c of chunks) expect(c.source.length).toBeLessThanOrEqual(800);
    expect(chunks.map((c) => c.sep_before + c.source).join("")).toBe(text);
    chunks.forEach((c, i) => expect(c.index).toBe(i));
  });

  it("splits a single huge line by sentences, then hard-cuts", () => {
    const line = "あ".repeat(700) + "。" + "い".repeat(300) + "。";
    const c = chunkText(line, 500);
    expect(c.every((x) => x.source.length <= 500)).toBe(true);
    expect(c.map((x) => x.sep_before + x.source).join("")).toBe(line);
  });

  it("keeps Persian sentence spacing", () => {
    const s = ("این یک جملهٔ آزمایشی است. ").repeat(40).trim();
    const c = chunkText(s, 300);
    expect(c.map((x) => x.sep_before + x.source).join("")).toBe(s);
    expect(c.slice(1).every((x) => x.sep_before === " ")).toBe(true);
  });

  it("join separators preserve paragraphs", () => {
    expect(joinSeparator("\n\n", "fa")).toBe("\n\n");
    expect(joinSeparator("\n", "ja")).toBe("\n");
    expect(joinSeparator("", "fa")).toBe(" ");
    expect(joinSeparator("", "ja")).toBe("");
    expect(joinSeparator("\n\u3000\n", "fa")).toBe("\n\n");
  });

  it("realigns dropped blank lines only when line counts match", () => {
    expect(alignLineStructure("a\n\nb\nc", "A\nB\nC")).toBe("A\n\nB\nC");
    expect(alignLineStructure("a\n\nb\nc", "A\nB")).toBe("A\nB");
  });
});

describe("persian orthography", () => {
  it("fixes Arabic letters and ZWNJ", () => {
    expect(normalizePersian("كتاب علي")).toBe("کتاب علی");
    expect(normalizePersian("من می روم و نمی دانم")).toBe("من می‌روم و نمی‌دانم");
    expect(normalizePersian("کتاب های من")).toBe("کتاب‌های من");
    expect(normalizePersian("سلام ، خوبی ؟")).toBe("سلام، خوبی؟");
  });
  it("leaves colloquial emphatic ها and correct text alone", () => {
    expect(normalizePersian("تنهایی نبینی ها")).toBe("تنهایی نبینی ها");
    const ok = "می‌خوام بیام، کتاب‌ها رو بیار.";
    expect(normalizePersian(ok)).toBe(ok);
    expect(normalizePersian("今日はいい天気")).toBe("今日はいい天気");
  });
});

describe("robust JSON parsing", () => {
  it("parses plain, fenced, wrapped, and sloppy JSON", () => {
    expect(parseModelJson('{"a":1}')).toEqual({ a: 1 });
    expect(parseModelJson('```json\n{"a":1}\n```')).toEqual({ a: 1 });
    expect(parseModelJson('Here you go:\n{"a":"x}y"} hope it helps')).toEqual({ a: "x}y" });
    expect(parseModelJson('{"a":[1,2,],}')).toEqual({ a: [1, 2] });
    expect(parseModelJson('{"t":"line1\nline2"}')).toEqual({ t: "line1\nline2" });
    expect(parseModelJson("no json here")).toBeUndefined();
    expect(parseModelJson("")).toBeUndefined();
  });
});

describe("error classification", () => {
  it("classifies Google errors", () => {
    expect(classifyHttp(429, '{"error":{"code":429,"message":"Quota exceeded for metric generate_content_free_tier_requests, limit: 500","status":"RESOURCE_EXHAUSTED","details":[{"quotaId":"GenerateRequestsPerDayPerProjectPerModel-FreeTier"}]}}')).toMatchObject({ kind: "quota_exhausted", detail: "per_day" });
    const perMin = classifyHttp(429, '{"error":{"code":429,"message":"Quota exceeded","status":"RESOURCE_EXHAUSTED","details":[{"quotaId":"GenerateRequestsPerMinutePerProjectPerModel-FreeTier"},{"retryDelay":"37s"}]}}');
    expect(perMin).toMatchObject({ kind: "quota_exhausted", detail: "per_minute", retry_after_ms: 37000 });
    expect(classifyHttp(503, '{"error":{"code":503,"message":"This model is currently experiencing high demand.","status":"UNAVAILABLE"}}').kind).toBe("model_overloaded");
    expect(classifyHttp(400, '{"error":{"code":400,"message":"User location is not supported for the API use.","status":"FAILED_PRECONDITION"}}').kind).toBe("region_blocked");
    expect(classifyHttp(400, '{"error":{"code":400,"message":"API key not valid. Please pass a valid API key.","status":"INVALID_ARGUMENT"}}').kind).toBe("invalid_key");
    expect(classifyHttp(403, '{"error":{"code":403,"message":"Permission denied","status":"PERMISSION_DENIED"}}').kind).toBe("invalid_key");
    expect(classifyHttp(504, "{}").kind).toBe("timeout");
    expect(classifyHttp(404, '{"error":{"message":"models/x is not found"}}')).toMatchObject({ kind: "unknown", detail: "model_not_found" });
    expect(classifyHttp(500, "oops").kind).toBe("unknown");
  });
  it("classifies thrown fetch errors", () => {
    expect(classifyThrown(new TypeError("fetch failed"), false).kind).toBe("upstream_unreachable");
    expect(classifyThrown(Object.assign(new Error("x"), { name: "AbortError" }), true).kind).toBe("timeout");
  });
  it("every kind has Persian text and a fix hint", () => {
    const e = makeError("model_overloaded");
    expect(e.message_fa).toMatch(/[\u0600-\u06ff]/);
    expect(e.fix_fa.length).toBeGreaterThan(10);
  });
  it("picks the most relevant final error", () => {
    expect(mostRelevant([makeError("quota_exhausted"), makeError("model_overloaded")]).kind).toBe("model_overloaded");
    expect(mostRelevant([makeError("quota_exhausted"), makeError("quota_exhausted")]).kind).toBe("quota_exhausted");
    expect(mostRelevant([makeError("model_overloaded"), makeError("invalid_key")]).kind).toBe("invalid_key");
  });
});

describe("misc", () => {
  it("detects language", () => {
    expect(detectLanguage("今日はいい天気ですね")).toBe("ja");
    expect(detectLanguage("امروز هوا خوب است")).toBe("fa");
    expect(detectLanguage("معنی 先輩 چیست؟")).toBe("fa");
    expect(detectLanguage("hello")).toBeNull();
  });
  it("computes the Pacific quota day and next midnight", () => {
    const now = new Date("2026-12-19T05:00:00Z"); // 21:00 PST Dec 18
    expect(pacificDate(now)).toBe("2026-12-18");
    expect(new Date(nextPacificMidnight(now)).toISOString()).toBe("2026-12-19T08:00:00.000Z");
    const summer = new Date("2026-07-01T12:00:00Z"); // 05:00 PDT
    expect(new Date(nextPacificMidnight(summer)).toISOString()).toBe("2026-07-02T07:00:00.000Z");
  });
});
