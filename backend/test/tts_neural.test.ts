import { describe, expect, it } from "vitest";
import { secMsGec } from "../src/edge_gec";
import { MemoryKV } from "../src/env";
import { buildSsml, escapeSsml, handleTtsNeural, synthEdge, validateNeural } from "../src/tts_neural";
import type { Connect, NeuralSocket } from "../src/tts_neural";

/** Crude sample (vulgar + sexual words): must reach the voice character for character. */
const CRUDE = "このクソ野郎、ちんこもまんこも言うぞ。セックスしようぜ、ぶっ殺すぞ！";

function fakeEdge(audio: Uint8Array[], sent: string[] = []): Connect {
  return async () => {
    let onMsg: (d: string | ArrayBuffer) => void = () => {};
    const sock: NeuralSocket = {
      send: (d) => {
        sent.push(d);
        if (d.includes("Path:ssml")) {
          setTimeout(() => {
            for (const a of audio) {
              const head = new TextEncoder().encode("X-RequestId:x\r\nContent-Type:audio/mpeg\r\nPath:audio\r\n");
              const b = new Uint8Array(2 + head.length + a.length);
              b[0] = head.length >> 8;
              b[1] = head.length & 0xff;
              b.set(head, 2);
              b.set(a, 2 + head.length);
              onMsg(b.buffer);
            }
            onMsg("X-RequestId:x\r\nPath:turn.end\r\n\r\n{}");
          }, 1);
        }
      },
      close: () => {},
      onMessage: (cb) => (onMsg = cb),
      onClose: () => {},
    };
    return sock;
  };
}

describe("tts-neural (Edge, unofficial)", () => {
  it("Sec-MS-GEC v2 matches edge-tts 7.4.2", () => {
    expect(secMsGec(1798260000.5)).toBe("2CFB5BAA8E71CF9E-DA55C59FF49FAFDDDF56382B43403A81B96CD45D6CC44952319F5037B419A56D");
    expect(secMsGec(1700000000)).toBe("2CD23A2CA0B2595A-F3C846C370E05F9CC83ACC5F995C5F5D87A4D0F14CE8936A0F902E64099E38A2");
  });

  it("validates: Japanese only, Nanami/Keita, Azure-only voices refused in Persian", () => {
    expect(validateNeural({ text: "سلام" })).toHaveProperty("error");
    expect(validateNeural({ text: "こんにちは", voice: "ja-JP-AoiNeural" })).toHaveProperty("error");
    expect(validateNeural({ text: "こんにちは", voice: "ja-JP-KeitaNeural" })).toMatchObject({ voice: "ja-JP-KeitaNeural", rate: 0 });
  });

  it("uncensored: the crude sentence reaches the SSML unchanged (only XML-escaped)", async () => {
    const v = validateNeural({ text: CRUDE }) as any;
    expect(v.text).toBe(CRUDE);
    expect(escapeSsml(CRUDE)).toBe(CRUDE);
    expect(buildSsml(v)).toContain(`>${CRUDE}</prosody>`);
    const sent: string[] = [];
    await synthEdge(v, fakeEdge([new Uint8Array([1, 2, 3])], sent));
    expect(sent.find((s) => s.includes("Path:ssml"))).toContain(CRUDE);
    expect(escapeSsml("a<b & 'c'")).toBe("a&lt;b &amp; &apos;c&apos;");
  });

  it("joins the audio frames, caches in KV, answers from the cache", async () => {
    const kv = new MemoryKV();
    const r1 = await handleTtsNeural({ text: "こんにちは" }, kv, "t", fakeEdge([new Uint8Array([1, 2]), new Uint8Array([3])]));
    expect(r1.status).toBe(200);
    expect(r1.body).toMatchObject({ audio_b64: btoa(String.fromCharCode(1, 2, 3)), mime: "audio/mpeg", cached: false, unofficial: true });
    const r2 = await handleTtsNeural({ text: "こんにちは" }, kv, "t", async () => {
      throw new Error("must not connect");
    });
    expect(r2.body).toMatchObject({ cached: true });
  });

  it("no audio → 502 with a Persian notice (the app falls back)", async () => {
    const r = await handleTtsNeural({ text: "テスト" }, new MemoryKV(), "t", fakeEdge([]));
    expect(r.status).toBe(502);
  });
});

describe("tts-neural word boundaries (1.7.6, Persian karaoke)", () => {
  function fakeEdgeWords(sent: string[]): Connect {
    return async () => {
      let onMsg: (d: string | ArrayBuffer) => void = () => {};
      const meta = (t: string, o: number, d: number) =>
        `X-RequestId:x\r\nContent-Type:application/json; charset=utf-8\r\nPath:audio.metadata\r\n\r\n` +
        JSON.stringify({ Metadata: [{ Type: "WordBoundary", Data: { Offset: o, Duration: d, text: { Text: t, Length: t.length, BoundaryType: "WordBoundary" } } }] });
      return {
        send: (d) => {
          sent.push(d);
          if (d.includes("Path:ssml")) {
            setTimeout(() => {
              const head = new TextEncoder().encode("X-RequestId:x\r\nContent-Type:audio/mpeg\r\nPath:audio\r\n");
              const b = new Uint8Array(2 + head.length + 2);
              b[1] = head.length;
              b.set(head, 2);
              b.set([7, 8], 2 + head.length);
              onMsg(meta("سلام", 1625000, 2375000));
              onMsg(b.buffer);
              onMsg(meta("می‌خواهم", 6250000, 3625000));
              onMsg("X-RequestId:x\r\nPath:turn.end\r\n\r\n{}");
            }, 1);
          }
        },
        close: () => {},
        onMessage: (cb) => (onMsg = cb),
        onClose: () => {},
      } as NeuralSocket;
    };
  }

  it("asks Edge for word boundaries only when requested, returns ms timings, caches them under their own key", async () => {
    const kv = new MemoryKV();
    const sent: string[] = [];
    const r = await handleTtsNeural({ text: "سلام می‌خواهم", voice: "fa-IR-DilaraNeural", boundaries: true }, kv, "t", fakeEdgeWords(sent));
    expect(r.status).toBe(200);
    expect(sent[0]).toContain('"wordBoundaryEnabled":"true"');
    expect((r.body as any).words).toEqual([
      ["سلام", 163, 400],
      ["می‌خواهم", 625, 988],
    ]);
    const again = await handleTtsNeural({ text: "سلام می‌خواهم", voice: "fa-IR-DilaraNeural", boundaries: true }, kv, "t", async () => {
      throw new Error("must not connect");
    });
    expect(again.body).toMatchObject({ cached: true, words: [["سلام", 163, 400], ["می‌خواهم", 625, 988]] });
    // a plain request is not answered from the word cache (old app / old key) and sends wordBoundaryEnabled false
    const sent2: string[] = [];
    const plain = await handleTtsNeural({ text: "سلام می‌خواهم", voice: "fa-IR-DilaraNeural" }, kv, "t", fakeEdgeWords(sent2));
    expect(sent2[0]).toContain('"wordBoundaryEnabled":"false"');
    expect((plain.body as any).words).toBeUndefined();
    expect((plain.body as any).cached).toBe(false);
  });

  it("parseWordBoundaries ignores other metadata and bad JSON", async () => {
    const { parseWordBoundaries } = await import("../src/tts_neural");
    expect(parseWordBoundaries("Path:audio.metadata\r\n\r\n{bad")).toEqual([]);
    expect(parseWordBoundaries('Path:audio.metadata\r\n\r\n{"Metadata":[{"Type":"SessionEnd","Data":{"Offset":1}}]}')).toEqual([]);
  });
});
