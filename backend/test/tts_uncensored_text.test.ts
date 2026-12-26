import { describe, expect, it } from "vitest";
import { buildTtsRequest, validateTts } from "../src/tts";

const CRUDE = "このクソ野郎、ちんこもまんこも言うぞ。セックスしようぜ、ぶっ殺すぞ！";

describe("/v1/tts keeps the exact text", () => {
  it("the crude sample reaches the Gemini TTS request unchanged", () => {
    const v = validateTts({ text: CRUDE }) as any;
    expect(v.text).toBe(CRUDE);
    const req = buildTtsRequest(v, v.model) as any;
    expect(req.input[0].content[0].text).toBe(CRUDE);
  });
});
