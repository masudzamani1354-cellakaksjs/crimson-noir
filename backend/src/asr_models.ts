// GET /v1/asr/model/<name> — the offline speech-recognition model files (TinyASR, Apache-2.0, Hugging Face
// TelegramMessenger/TinyASR at a pinned revision) streamed through this Worker with Range, because Hugging Face and
// GitHub do not open from Iran. Only the three files the app uses are allowed; the app checks each file's SHA-256.
// Public and read-only (like /v1/app/*). Nothing is stored here; the app downloads only after the user asks.
import { streamFile, type AppFile } from "./app_update";

export const ASR_REV = "0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239";
export const ASR_FILES: Record<string, { size: number; sha256: string }> = {
  "fa.tzf.gz": { size: 35815690, sha256: "88dce8f9af55e337f325834222808017fe5764a35e5a8ac52375b4779808e71f" },
  "ja.tzf.gz": { size: 38764152, sha256: "a45ae9ceefd835f445129186d305162ee40a2c7603b2c8bd762e4a51cbb303d7" },
  "silero_vad.onnx.gz": { size: 1936861, sha256: "4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13" },
};

type FetchLike = (url: string, init?: RequestInit) => Promise<Response>;

export function asrFile(name: string): AppFile | null {
  const f = ASR_FILES[name];
  if (!f) return null;
  return { name, size: f.size, sha256: f.sha256, url: `https://huggingface.co/TelegramMessenger/TinyASR/resolve/${ASR_REV}/models/${name}` };
}

/** Routes /v1/asr/model/*; null when [path] is not one of them. */
export async function handleAsrModel(req: Request, path: string, fetchFn: FetchLike): Promise<Response | null> {
  if (req.method !== "GET" && req.method !== "HEAD") return null;
  const m = /^\/v1\/asr\/model\/([A-Za-z0-9._-]{1,40})$/.exec(path);
  if (!m) return null;
  const f = asrFile(m[1]);
  if (!f) {
    return new Response(JSON.stringify({ error: { code: "not_found", message: `no model ${m[1]}`, message_fa: "این فایل مدل تشخیص گفتار نیست." } }), {
      status: 404,
      headers: { "content-type": "application/json; charset=utf-8" },
    });
  }
  return streamFile(req, f, fetchFn as any, "application/gzip");
}
