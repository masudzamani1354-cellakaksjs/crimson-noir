import { describe, expect, it } from "vitest";
import { asrFile, ASR_FILES, handleAsrModel } from "../src/asr_models";

describe("asr model proxy (1.7.6)", () => {
  it("only the three pinned files, streamed from the pinned Hugging Face revision with Range", async () => {
    const seen: { url: string; range: string | null }[] = [];
    const fetchFn = async (url: string, init?: RequestInit) => {
      seen.push({ url, range: new Headers(init?.headers).get("range") });
      return new Response(new Uint8Array([1, 2, 3]), { status: 206, headers: { "content-length": "3", "content-range": "bytes 10-12/35815690" } });
    };
    const r = await handleAsrModel(new Request("https://x/v1/asr/model/fa.tzf.gz", { headers: { range: "bytes=10-" } }), "/v1/asr/model/fa.tzf.gz", fetchFn);
    expect(r!.status).toBe(206);
    expect(r!.headers.get("x-file-sha256")).toBe(ASR_FILES["fa.tzf.gz"].sha256);
    expect(r!.headers.get("content-range")).toBe("bytes 10-12/35815690");
    expect(seen[0].url).toBe(asrFile("fa.tzf.gz")!.url);
    expect(seen[0].url).toContain("/resolve/0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239/models/fa.tzf.gz");
    expect(seen[0].range).toBe("bytes=10-");
  });

  it("anything else: 404 / not routed", async () => {
    const f = async () => new Response("x");
    expect((await handleAsrModel(new Request("https://x/v1/asr/model/en.tzf.gz"), "/v1/asr/model/en.tzf.gz", f))!.status).toBe(404);
    expect(await handleAsrModel(new Request("https://x/v1/other"), "/v1/other", f)).toBeNull();
    expect(await handleAsrModel(new Request("https://x/v1/asr/model/fa.tzf.gz", { method: "POST" }), "/v1/asr/model/fa.tzf.gz", f)).toBeNull();
  });
});
