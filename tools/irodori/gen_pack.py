#!/usr/bin/env python3
"""Pre-generates an Irodori-TTS v5-Small voice pack for Crimson Noir's FIXED content (offline, CPU runner).

Why offline: Irodori-TTS-v5-Small is a 1.19B-parameter flow-matching DiT (FP32 weights ≈ 4.8 GB, 40 sampling
steps, PyTorch). It cannot run on a phone such as a Galaxy A17 nor inside a Cloudflare Worker, so free text stays
with VOICEVOX on the phone; fixed lines (dialogues, …) are generated here once and downloaded as a pack.

Model use, exactly as published (huggingface.co/Aratako/Irodori-TTS-v5-Small, MIT):
  * checkpoint Aratako/Irodori-TTS-v5-Small, the inference runtime's DEFAULT settings (steps, CFG scales,
    duration predictor, watermark) — nothing is overridden except a fixed seed per line (reproducible);
  * no Style caption and no added tags (the published default); the speaker comes from one of the two Voice
    captions published verbatim on the model card (adult male / young woman), chosen by the line's gender;
  * never a seductive caption (Crimson Noir rule; no caption here describes one);
  * the text is spoken exactly as written in the content (uncensored: no word is softened or dropped).

Readings (goal: 100 %): the expected reading is the content's VERIFIED kana (the same field the bundled VOICEVOX
clips use; furigana tokens `tok`), after the correction dictionary app/assets/voice/reading_corrections.json.
  pass 1 — the text with every dictionary word, number and Latin word written in kana (the model reads the
           rest of the kanji);
  check  — faster-whisper (Japanese) transcribes the clip; the transcript in kana is compared with the expected
           reading (data/voice/voice_qa.py: same normalisation and CER);
  pass 2 — on any mismatch the line is regenerated from the FULL kana reading (every kanji word in kana),
           up to --retries seeds; a line that still does not match is left out of the pack and listed.
Karaoke: per-mora timings come from Whisper's word timestamps aligned to the expected morae (real audio
alignment, not an estimate); the app's karaoke reads them like the VOICEVOX clips' timings.

Usage:
  python3 tools/irodori/gen_pack.py --set dialogues --out build/irodori [--shard 0/4] [--limit N]
  python3 tools/irodori/gen_pack.py --merge build/irodori/shard-*/ --out build/irodori/pack
Outputs: <out>/clips/<id>.ogg (Opus in Ogg), <out>/index.json ({id: {file, moras, ms, slot, voice, input, asr}}),
<out>/stats.json + stats.md (exact / near / failed, per pass).
"""
from __future__ import annotations

import argparse
import difflib
import glob
import hashlib
import json
import os
import re
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "data" / "voice"))
import voice_qa as qa  # noqa: E402  (norm_kana, to_kana, lev, num_kana)

CHECKPOINT = "Aratako/Irodori-TTS-v5-Small"
# Voice captions published on the model card (Audio Samples, "Voice Design"), verbatim.
VOICE_MALE = "温かみのある響きと、滑らかで澄んだ低めの音域を持つ大人の男性の声。"
VOICE_FEMALE = "A young woman with a bright, clear, slightly high-pitched voice."
CORRECTIONS = json.loads((ROOT / "app/assets/voice/reading_corrections.json").read_text())["entries"]
NEAR_CER = 0.10  # a mismatch this small that pass 2 does not fix is ASR noise on a correct reading (logged)

KANJI = re.compile(r"[\u3400-\u9FFF\uF900-\uFAFF々〆]")
NEEDS = re.compile(r"[\u3400-\u9FFF\uF900-\uFAFF々〆0-9０-９A-Za-zＡ-Ｚａ-ｚ]")


def items(set_name: str) -> list[dict]:
    """Lines of a content set: id, ja, verified kana, furigana tokens, voice slot."""
    if set_name == "dialogues":
        d = json.loads((ROOT / "app/assets/content/dialogues.json").read_text())
        return [
            {"id": ln["id"], "ja": ln["ja"], "kana": ln["kana"], "tok": ln.get("tok") or [], "slot": ln["slot"]}
            for dl in d["dialogues"] for ln in dl["lines"]
        ]
    raise SystemExit(f"unknown set {set_name}")


def apply_corrections(text: str) -> str:
    for e in sorted(CORRECTIONS, key=lambda e: -len(e["surface"])):
        text = text.replace(e["surface"], e["kana"])
    return text


def annotated(it: dict, full: bool) -> str:
    """Pass-1 text (dictionary words, numbers, Latin in kana) or, with full, every kanji word in kana."""
    toks = it["tok"]
    if not toks or "".join(t[0] for t in toks) != it["ja"]:
        return apply_corrections(it["kana"]) if full else apply_corrections(it["ja"])
    out = []
    for surf, _romaji, kana in toks:
        corr = next((e["kana"] for e in CORRECTIONS if e["surface"] == surf), None)
        if corr:
            out.append(corr)
        elif kana and (re.search(r"[0-9０-９A-Za-zＡ-Ｚａ-ｚ]", surf) or (full and KANJI.search(surf))):
            out.append(kana)
        else:
            out.append(surf)
    return apply_corrections("".join(out))


def expected_kana(it: dict) -> str:
    # the verified kana, with the dictionary's readings where a dictionary word appears in the text
    return it["kana"]


def voice_for(slot: str) -> tuple[str, str]:
    female = slot.startswith("f_") or slot in ("idol",)
    return ("female", VOICE_FEMALE) if female else ("male", VOICE_MALE)


def seed_for(it_id: str, attempt: int) -> int:
    return int(hashlib.sha256(f"{it_id}#{attempt}".encode()).hexdigest()[:8], 16)


# ------------------------------------------------------------------------------------------------ alignment

def morae(kana: str) -> list[str]:
    out: list[str] = []
    for ch in qa.norm_kana(kana):
        if ch in "ゃゅょぁぃぅぇぉゎ" and out:
            out[-1] += ch
        else:
            out.append(ch)
    return out


def align(expected: str, words: list[tuple[str, float, float]]) -> list[list]:
    """Expected morae with times from Whisper words: each heard mora gets an even share of its word's span;
    expected morae take the time of the heard mora they match, unmatched ones are interpolated between
    neighbours. Returns [[mora, start_ms, end_ms], ...]."""
    exp = morae(expected)
    heard: list[tuple[str, float, float]] = []
    for w, s, e in words:
        ms = morae(qa.to_kana(w))
        if not ms:
            continue
        step = (e - s) / len(ms)
        for i, m in enumerate(ms):
            heard.append((m, s + i * step, s + (i + 1) * step))
    times: list[tuple[float, float] | None] = [None] * len(exp)
    sm = difflib.SequenceMatcher(a=exp, b=[h[0] for h in heard], autojunk=False)
    for a, b, n in sm.get_matching_blocks():
        for k in range(n):
            times[a + k] = (heard[b + k][1], heard[b + k][2])
    # interpolate the gaps
    known = [i for i, t in enumerate(times) if t]
    if not known:
        s0 = words[0][1] if words else 0.0
        e0 = words[-1][2] if words else 0.0
        step = (e0 - s0) / max(1, len(exp))
        return [[m, round((s0 + i * step) * 1000), round((s0 + (i + 1) * step) * 1000)] for i, m in enumerate(exp)]
    out = []
    for i, m in enumerate(exp):
        if times[i] is None:
            prev = max((k for k in known if k < i), default=None)
            nxt = min((k for k in known if k > i), default=None)
            ps = times[prev][1] if prev is not None else (words[0][1] if words else 0.0)
            ns = times[nxt][0] if nxt is not None else (words[-1][2] if words else ps)
            lo = prev if prev is not None else -1
            hi = nxt if nxt is not None else len(exp)
            frac0 = (i - lo - 1) / max(1, hi - lo - 1)
            frac1 = (i - lo) / max(1, hi - lo - 1)
            times[i] = (ps + (ns - ps) * frac0, ps + (ns - ps) * frac1)
        out.append([m, round(times[i][0] * 1000), round(times[i][1] * 1000)])
    return out


# ------------------------------------------------------------------------------------------------ generation

def run(args) -> None:
    import torch  # noqa: F401
    from faster_whisper import WhisperModel
    from irodori_tts.inference_runtime import InferenceRuntime, RuntimeKey, SamplingRequest, download_hf_checkpoint, save_wav

    torch.set_num_threads(os.cpu_count() or 4)
    all_items = items(args.set)
    k, n = (int(x) for x in args.shard.split("/"))
    todo = [it for i, it in enumerate(all_items) if i % n == k]
    if args.limit:
        todo = todo[: args.limit]
    out = Path(args.out)
    (out / "clips").mkdir(parents=True, exist_ok=True)
    ckpt = download_hf_checkpoint(CHECKPOINT)
    rt = InferenceRuntime.from_key(RuntimeKey(checkpoint=ckpt, model_device="cpu"))
    asr = WhisperModel(os.environ.get("CN_ASR_MODEL", "small"), device="cpu", compute_type="int8", download_root="/tmp/whisper")
    index, log = {}, []
    t_all = time.time()
    for it in todo:
        exp = expected_kana(it)
        gender, caption = voice_for(it["slot"])
        best = None
        for attempt in range(1 + args.retries):
            full = attempt > 0
            text = annotated(it, full=full)
            t0 = time.time()
            res = rt.synthesize(SamplingRequest(text=text, voice_caption=caption, seed=seed_for(it["id"], attempt)))
            gen_s = time.time() - t0
            wav = out / "clips" / f"{it['id']}.wav"
            save_wav(str(wav), res.audio, res.sample_rate)
            segs, _ = asr.transcribe(str(wav), language="ja", beam_size=5, word_timestamps=True, condition_on_previous_text=False)
            segs = list(segs)
            heard = "".join(s.text for s in segs)
            words = [(w.word, w.start, w.end) for s in segs for w in (s.words or [])]
            c, e_norm, h_norm = qa.cer(exp, heard)
            rec = {"id": it["id"], "attempt": attempt, "input": "full-kana" if full else "annotated", "text": text, "seed": seed_for(it["id"], attempt),
                   "cer": round(c, 4), "expected": e_norm, "heard": h_norm, "asr": heard, "gen_s": round(gen_s, 1)}
            log.append(rec)
            print(json.dumps(rec, ensure_ascii=False), flush=True)
            if best is None or c < best[0]["cer"]:
                best = (rec, wav.read_bytes(), words)
            if c == 0:
                break
        rec, wav_bytes, words = best
        status = "exact" if rec["cer"] == 0 else ("near" if rec["cer"] <= NEAR_CER else "failed")
        wav = out / "clips" / f"{it['id']}.wav"
        wav.write_bytes(wav_bytes)
        if status == "failed":
            wav.unlink()
            index_entry = None
        else:
            ogg = out / "clips" / f"{it['id']}.ogg"
            subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", str(wav), "-ac", "1", "-c:a", "libopus", "-b:a", "32k", "-map_metadata", "-1", str(ogg)], check=True)
            wav.unlink()
            dur = float(subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", str(ogg)], capture_output=True, text=True).stdout.strip() or 0)
            index_entry = {"file": f"{it['id']}.ogg", "moras": align(exp, words), "ms": round(dur * 1000), "slot": it["slot"], "voice": gender,
                           "input": rec["input"], "seed": rec["seed"], "cer": rec["cer"], "status": status}
            index[it["id"]] = index_entry
        log.append({"id": it["id"], "final": status, "cer": rec["cer"]})
    (out / "index.json").write_text(json.dumps(index, ensure_ascii=False))
    (out / "log.jsonl").write_text("\n".join(json.dumps(r, ensure_ascii=False) for r in log))
    print(f"done {len(todo)} lines in {time.time() - t_all:.0f} s", flush=True)


def merge(args) -> None:
    out = Path(args.out)
    (out / "clips").mkdir(parents=True, exist_ok=True)
    index, log = {}, []
    for d in args.merge:
        d = Path(d)
        index.update(json.loads((d / "index.json").read_text()))
        log += [json.loads(l) for l in (d / "log.jsonl").read_text().splitlines() if l.strip()]
        for f in glob.glob(str(d / "clips" / "*.ogg")):
            os.replace(f, out / "clips" / os.path.basename(f))
    finals = [r for r in log if "final" in r]
    attempts = [r for r in log if "attempt" in r]
    stats = {
        "checkpoint": CHECKPOINT, "settings": "inference runtime defaults; no style caption, no tags; published voice captions; fixed seed per line",
        "lines": len(finals), "exact": sum(r["final"] == "exact" for r in finals), "near": sum(r["final"] == "near" for r in finals),
        "failed": [r["id"] for r in finals if r["final"] == "failed"],
        "pass1_exact": sum(1 for r in attempts if r["attempt"] == 0 and r["cer"] == 0),
        "regenerated_full_kana": sorted({r["id"] for r in attempts if r["attempt"] > 0}),
        "mean_gen_s": round(sum(r["gen_s"] for r in attempts) / max(1, len(attempts)), 1),
    }
    (out / "index.json").write_text(json.dumps(index, ensure_ascii=False))
    (out / "stats.json").write_text(json.dumps(stats, ensure_ascii=False, indent=1))
    (out / "log.jsonl").write_text("\n".join(json.dumps(r, ensure_ascii=False) for r in log))
    md = [f"# Irodori pack: {stats['lines']} lines", "",
          f"- exact reading (Whisper = verified kana): {stats['exact']}", f"- near (CER ≤ {NEAR_CER:.0%}, kept): {stats['near']}",
          f"- failed (left out): {len(stats['failed'])} {', '.join(stats['failed'])}", f"- exact on pass 1 (annotated text): {stats['pass1_exact']}",
          f"- regenerated from full kana: {len(stats['regenerated_full_kana'])}", f"- mean generation time per attempt (CPU): {stats['mean_gen_s']} s", ""]
    md += ["| id | final | CER | expected | heard |", "|---|---|---|---|---|"]
    for r in finals:
        if r["final"] != "exact":
            last = [a for a in attempts if a["id"] == r["id"]][-1]
            md.append(f"| {r['id']} | {r['final']} | {r['cer']} | {last['expected']} | {last['heard']} |")
    (out / "stats.md").write_text("\n".join(md) + "\n")
    print(json.dumps(stats, ensure_ascii=False, indent=1))


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--set", default="dialogues")
    ap.add_argument("--out", required=True)
    ap.add_argument("--shard", default="0/1")
    ap.add_argument("--limit", type=int, default=0)
    ap.add_argument("--retries", type=int, default=2)
    ap.add_argument("--merge", nargs="*")
    a = ap.parse_args()
    merge(a) if a.merge else run(a)
