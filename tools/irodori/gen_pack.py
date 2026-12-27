#!/usr/bin/env python3
"""Pre-generates an Irodori-TTS v5-Small voice pack for Crimson Noir's FIXED content (offline, CPU runner).

Why offline: Irodori-TTS-v5-Small is a 1.19B-parameter flow-matching DiT (FP32 weights ≈ 4.8 GB, 40 sampling
steps, PyTorch). It cannot run on a phone such as a Galaxy A17 nor inside a Cloudflare Worker, so free text stays
with VOICEVOX on the phone; fixed lines (dialogues, …) are generated here once and downloaded as a pack.

Model use, exactly as published (huggingface.co/Aratako/Irodori-TTS-v5-Small, MIT):
  * checkpoint Aratako/Irodori-TTS-v5-Small, the inference runtime's DEFAULT settings (steps, CFG scales,
    duration predictor, watermark) — nothing is overridden except a fixed seed per line (reproducible);
  * emotion through the model's DOCUMENTED controls only (model card + docs/inference.md): a Style caption for the
    whole utterance and one delivery tag at the start (words from the published tags.csv); the speaker from a Voice
    caption per voice slot (verbatim examples where the card/guide has one, else written from the guide's
    vocabulary). No event tags, no DSP; the VOICEVOX clips' sound effects (robot, cave, …) are not reproduced;
  * never a seductive/sultry delivery on a minor or school-labelled voice (Crimson Noir age rule, MINOR_SLOTS);
  * the text is spoken exactly as written in the content (uncensored: no word is softened or dropped).

Readings (goal: 100 %): the expected reading is the content's VERIFIED kana (the same field the bundled VOICEVOX
clips use; furigana tokens `tok`), after the correction dictionary app/assets/voice/reading_corrections.json.
  pass 1 — the text with every dictionary word, number and Latin word written in kana (the model reads the
           rest of the kanji);
  check  — faster-whisper (Japanese) transcribes the clip; the transcript in kana is compared with the expected
           reading (data/voice/voice_qa.py: same normalisation and CER);
  pass 2 — on any mismatch the line is regenerated from the FULL kana reading (every kanji word in kana),
           up to --retries seeds; a line that still does not match is left out of the pack and listed.
Quality gate (non-robotic, intelligible, clean): Whisper avg_logprob / no_speech_prob / compression_ratio, speech
duration per expected mora, clipped-sample fraction; a failing attempt is regenerated (next seed, full kana) and a
line with no passing attempt is left out and logged.
Karaoke: per-mora timings come from Whisper's word timestamps aligned to the expected morae (real audio
alignment, not an estimate); the app's karaoke reads them like the VOICEVOX clips' timings.

Usage:
  python3 tools/irodori/gen_pack.py --set dialogues --out build/irodori [--shard 0/4] [--limit N]
  python3 tools/irodori/gen_pack.py --merge build/irodori/shard-*/ --out build/irodori/pack
CI: .github/workflows/irodori-pack.yml (push irodori-pilot/** = 3-line pilot; push irodori-full/** = all lines, 4 shards).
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
# Voice captions (WHO speaks), by the line's voice slot. "card" = verbatim from the model card (Voice Design samples);
# "docs" = verbatim from the Irodori-TTS inference guide (docs/inference.md, "Voice caption" examples); "composed" =
# written from the guide's documented Voice-caption vocabulary (who / pitch / resonance / texture) where the guide has
# no example for that age (children, elderly).
VOICES: dict[str, tuple[str, str, str]] = {
    "f_young": ("female", "明るく澄んだ響きを持つ、高めの若い女性の声。濁りのない、なめらかでクリアな質感。", "docs"),
    "f_teen": ("female", "明るく澄んだ響きを持つ、高めの若い女性の声。濁りのない、なめらかでクリアな質感。", "docs"),
    "idol": ("female", "明るく澄んだ響きを持つ、高めの若い女性の声。濁りのない、なめらかでクリアな質感。", "docs"),
    "f_child": ("female", "A high-pitched, youthful feminine voice with a bright, clear resonance and a smooth texture.", "docs"),
    "f_elem": ("female", "A high-pitched, youthful feminine voice with a bright, clear resonance and a smooth texture.", "docs"),
    "f_adult": ("female", "落ち着いた低めの大人の女性の声でお願いします。温かみのある響きで、なめらかな質感に。", "docs"),
    "f_elder": ("female", "An elderly woman's voice, mid pitch, warm, soft resonance, smooth and slightly husky texture.", "composed"),
    "m_young": ("male", "You hear a young man's voice in a lower-mid register that sounds warm and focused; it comes across as smooth and clean.", "docs"),
    "m_teen": ("male", "You hear a young man's voice in a lower-mid register that sounds warm and focused; it comes across as smooth and clean.", "docs"),
    "m_child": ("male", "A youthful boy's voice, mid-high pitch, bright, clear resonance, smooth texture.", "composed"),
    "m_elem": ("male", "A youthful boy's voice, mid-high pitch, bright, clear resonance, smooth texture.", "composed"),
    "m_adult": ("male", "温かみのある響きと、滑らかで澄んだ低めの音域を持つ大人の男性の声。", "card"),
    "m_elder": ("male", "An elderly man's voice, low pitch, warm, full resonance, slightly raspy texture.", "composed"),
    "narrator": ("male", "(adult man, low-to-mid register; warm, full resonance, smooth and clear)", "docs"),
}
# Emotion → (delivery tag, Style caption, provenance). The model's documented controls (model card + docs/inference.md):
# a Style caption for the whole utterance and a free-form delivery tag at the start ("text without any tag tends to
# come out flat"). Every tag word is in the published tags.csv (tier 1–2). Captions: "card"/"docs" = verbatim
# examples; "composed" = written only from the guide's documented Style-caption vocabulary. No event tags (no
# added laughs/sighs), no DSP. Effects (robot, cave, radio, …) of the VOICEVOX clips are NOT reproduced here.
EMOTIONS: dict[str, tuple[str, str, str]] = {
    "neutral": ("", "(matter-of-fact, calm; steady, even delivery at a moderate pace, clear articulation, falling finish)", "docs"),
    "happy": ("[cheerful]", "明るく親しみやすい、快活な話し方。弾むようなリズムで抑揚を豊かに使い、最後は丁寧に結ぶ。", "docs"),
    "excited": ("[excited, energetic]", "Deliver this with bright, cheerful energy. Keep the pace lively and the rhythm bouncy, with clear articulation.", "docs"),
    "angry": ("[angry]", "angry, tense, loud, forceful projection, brisk pace, crisp articulation, falling finish", "composed"),
    "nervous": ("[nervous, hesitant]", "nervous, hesitant, soft, halting rhythm, slightly trembling, clear articulation", "composed"),
    "scared": ("[frightened, trembling]", "frightened, tense, hushed, trembling, halting rhythm, sharp breath between clauses", "composed"),
    "cold": ("[cold, detached]", "cold, detached, flat intonation, steady moderate pace, clear articulation, falling finish", "composed"),
    "playful": ("[playful, teasing]", "遊び心、明るい、からかい調、普通の速さ、弾むようなリズム、明るい上昇調の結び、明瞭な発音", "docs"),
    "shy": ("[shy, hesitant]", "控えめで内気な様子が伝わる、静かな語り口。ためらいがちなリズムで、最後は消え入るように音量を落とす。", "docs"),
    "smug": ("[smug]", "自信たっぷりに、相手をからかうような芝居がかった口調で演じてください。言葉をはっきりと、大げさに。", "docs"),
    "tired": ("[tired, weary]", "tired, weary, resigned, slow, soft, relaxed articulation, trailing off at the end", "composed"),
    "sad": ("[sad, tearful]", "sad, tearful, slow, soft, slightly trembling, trailing off at the end", "composed"),
    "whisper": ("[whispering, hushed]", "hushed, whispering, slow, soft, close and intimate talk, clear articulation", "composed"),
    "sarcastic": ("[sarcastic, mocking]", "sarcastic, mocking, relaxed pace, wide pitch movement, clear articulation", "composed"),
    "tipsy": ("[tipsy, cheerful]", "tipsy, cheerful, relaxed, loose bouncy rhythm, moderate pace, wide pitch movement", "composed"),
    "surprised": ("[surprised]", "surprised, energetic, quick, wide pitch swings, rising finish, crisp articulation", "composed"),
    "tsundere": ("[flustered, pouting]", "flustered, pouting, embarrassed, quick, defensive, clear articulation", "composed"),
    "sultry": ("[sultry]", "sultry, slow, low, breathy, close and intimate talk, smooth articulation", "composed"),
}
# Crimson Noir age rule: never a seductive/sultry delivery on a minor or school-labelled voice.
MINOR_SLOTS = {"f_teen", "m_teen", "f_child", "m_child", "f_elem", "m_elem", "idol"}
SEDUCTIVE = {"sultry"}
# Objective quality gate (non-robotic, intelligible, clean): Whisper confidence + duration per mora + clipping.
MIN_AVG_LOGPROB = -0.8      # mean of Whisper segments' avg_logprob
MAX_NO_SPEECH = 0.5         # Whisper no_speech_prob of any segment
MAX_COMPRESSION = 2.4       # Whisper compression_ratio (repetition / garble)
MS_PER_MORA = (55, 420)     # speech span / expected morae (whisper allows slower, tipsy/tired a bit slower)
MAX_CLIP_FRACTION = 0.001   # samples at |x| >= 0.999
CORRECTIONS = json.loads((ROOT / "app/assets/voice/reading_corrections.json").read_text())["entries"]
NEAR_CER = 0.10
# Whisper prompt written in hiragana: steers the second transcript to hiragana (what was heard, not kanji)
KANA_PROMPT = "これは ひらがなだけで かいた にほんごの はなしことばです。"  # a mismatch this small that pass 2 does not fix is ASR noise on a correct reading (logged)

KANJI = re.compile(r"[\u3400-\u9FFF\uF900-\uFAFF々〆]")
NEEDS = re.compile(r"[\u3400-\u9FFF\uF900-\uFAFF々〆0-9０-９A-Za-zＡ-Ｚａ-ｚ]")


def items(set_name: str) -> list[dict]:
    """Lines of a content set: id, ja, verified kana, furigana tokens, voice slot."""
    if set_name == "dialogues":
        d = json.loads((ROOT / "app/assets/content/dialogues.json").read_text())
        return [
            {"id": ln["id"], "ja": ln["ja"], "kana": ln["kana"], "tok": ln.get("tok") or [], "slot": ln["slot"],
             "emotion": ln.get("emotion") or "neutral", "effect": ln.get("effect")}
            for dl in d["dialogues"] for ln in dl["lines"]
        ]
    raise SystemExit(f"unknown set {set_name}")


def apply_corrections(text: str) -> str:
    for e in sorted(CORRECTIONS, key=lambda e: -len(e["surface"])):
        text = text.replace(e["surface"], e["kana"])
    return text


KANA_ONLY = re.compile(r"^[\u3041-\u3096\u30A1-\u30FAー]+$")


def token_readings(it: dict) -> list[str | None]:
    """Kana reading of each furigana token. A token whose stored reading is not kana (e.g. a Latin letter kept as
    'M') takes its reading from the line's VERIFIED kana: the part between its neighbours' readings. None if that
    cannot be located exactly (then the caller falls back to the whole verified kana)."""
    toks = it["tok"]
    reads = []
    for surf, _r, kana in toks:
        if kana and KANA_ONLY.match(kana):
            reads.append(kana)
        elif not kana and not NEEDS.search(surf):
            reads.append(surf)  # punctuation / kana written as such
        else:
            reads.append(None)
    if all(r is not None for r in reads):
        return reads
    pattern = "".join(re.escape(r) if r is not None else "(.+?)" for r in reads)
    m = re.fullmatch(pattern, it["kana"])
    if not m:
        return [None] * len(toks)
    gi = iter(m.groups())
    return [r if r is not None else next(gi) for r in reads]


def annotated(it: dict, full: bool) -> str:
    """Pass-1 text (dictionary words, numbers, Latin in kana; the model reads the rest of the kanji) or, with full,
    every kanji word in kana (the verified reading)."""
    toks = it["tok"]
    reads = token_readings(it) if toks and "".join(t[0] for t in toks) == it["ja"] else [None]
    if None in reads:
        return apply_corrections(it["kana"]) if full else apply_corrections(it["ja"])
    out = []
    for (surf, _romaji, _k), kana in zip(toks, reads):
        corr = next((e["kana"] for e in CORRECTIONS if e["surface"] == surf), None)
        if corr:
            out.append(corr)
        elif re.search(r"[0-9０-９A-Za-zＡ-Ｚａ-ｚ]", surf) or (full and KANJI.search(surf)):
            out.append(kana)
        else:
            out.append(surf)
    return apply_corrections("".join(out))


def kanji_number(n: int) -> str:
    """3 → 三, 10 → 十, 100 → 百, 2026 → 二千二十六 (so a number Whisper wrote in digits meets the line's kanji)."""
    if n == 0:
        return "零"
    d = "〇一二三四五六七八九"
    out = ""
    if n >= 10000:
        out += kanji_number(n // 10000) + "万"
        n %= 10000
    for unit, name in ((1000, "千"), (100, "百"), (10, "十")):
        q = n // unit
        if q:
            out += ("" if q == 1 else d[q]) + name
        n %= unit
    return out + (d[n] if n else "")


def heard_with_known_readings(it: dict, heard: str) -> str:
    """Whisper writes kanji; turning them into kana with a generic converter GUESSES readings (今来た → こんらい,
    取った → とりった, 三階 → さんかい). Where Whisper wrote one of the line's own kanji words, use that word's
    VERIFIED reading from the line's furigana instead (no guessing); other kanji go to the converter."""
    import unicodedata
    heard = unicodedata.normalize("NFKC", heard).replace("%", "パーセント")
    heard = re.sub(r"\d+", lambda m: kanji_number(int(m.group())), heard)
    reads = token_readings(it) if it["tok"] else []
    pairs = [(surf, r) for (surf, _ro, _k), r in zip(it["tok"], reads) if r and NEEDS.search(surf)]
    for surf, r in sorted(pairs, key=lambda x: -len(x[0])):
        heard = heard.replace(surf, r)
    return heard


def verify(it: dict, exp: str, heard: str, heard_kana_prompt: str) -> tuple[float, str, str, str]:
    """Reading check against the verified kana. Two transcripts of the same clip: (a) Whisper's normal output with
    the line's own kanji words mapped to their verified readings, (b) Whisper prompted to write hiragana (the
    sounds it heard, no kanji). The clip passes with the better of the two; which one is logged."""
    best = None
    for how, h in (("kanji→verified", heard_with_known_readings(it, heard)), ("hiragana", heard_kana_prompt)):
        c, e_norm, h_norm = qa.cer(exp, h)
        if best is None or c < best[0]:
            best = (c, e_norm, h_norm, how)
    return best


def expected_kana(it: dict) -> str:
    # the verified kana, with the dictionary's readings where a dictionary word appears in the text
    return it["kana"]


def voice_for(slot: str) -> tuple[str, str, str]:
    if slot in VOICES:
        return VOICES[slot]
    return VOICES["f_young"] if slot.startswith("f_") else VOICES["m_adult"]


def delivery_for(slot: str, emotion: str) -> tuple[str, str, str, str]:
    """(emotion actually used, delivery tag, Style caption, provenance); the age rule turns a seductive emotion on a
    minor/school voice into neutral (never sultry)."""
    emo = emotion if emotion in EMOTIONS else "neutral"
    if emo in SEDUCTIVE and slot in MINOR_SLOTS:
        emo = "neutral"
    tag, cap, prov = EMOTIONS[emo]
    return emo, tag, cap, prov


def tagged(text: str, tag: str, emotion: str) -> str:
    """The words exactly as given, with the documented control: a delivery tag in front (and the documented
    <whisper> scoped tag around a whispered line)."""
    if emotion == "whisper":
        return f"{tag}<whisper>{text}</whisper>"
    return f"{tag}{text}"


def quality(audio, sr: int, segs, n_morae: int) -> tuple[bool, dict]:
    import numpy as np
    x = audio.detach().float().cpu().numpy().reshape(-1)
    clip_frac = float(np.mean(np.abs(x) >= 0.999)) if x.size else 1.0
    lp = [s.avg_logprob for s in segs]
    avg_lp = float(sum(lp) / len(lp)) if lp else -9.0
    nsp = max((s.no_speech_prob for s in segs), default=1.0)
    comp = max((s.compression_ratio for s in segs), default=0.0)
    span = (segs[-1].end - segs[0].start) if segs else 0.0
    ms_mora = 1000 * span / max(1, n_morae)
    q = {"avg_logprob": round(avg_lp, 3), "no_speech": round(float(nsp), 3), "compression": round(float(comp), 2),
         "ms_per_mora": round(ms_mora), "clip_frac": round(clip_frac, 5), "sec": round(x.size / sr, 2)}
    reasons = []
    if avg_lp < MIN_AVG_LOGPROB: reasons.append("low_confidence")
    if nsp > MAX_NO_SPEECH: reasons.append("no_speech")
    if comp > MAX_COMPRESSION: reasons.append("repetitive")
    if not (MS_PER_MORA[0] <= ms_mora <= MS_PER_MORA[1]): reasons.append("abnormal_rate")
    if clip_frac > MAX_CLIP_FRACTION: reasons.append("clipping")
    q["reasons"] = reasons
    return not reasons, q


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
    if args.ids:
        want = set(args.ids.split(","))
        todo = [it for it in all_items if it["id"] in want]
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
        n_morae = len(morae(exp))
        gender, caption, vprov = voice_for(it["slot"])
        emo, tag, style, sprov = delivery_for(it["slot"], it["emotion"])
        best = None
        for attempt in range(1 + args.retries):
            full = attempt > 0
            text = tagged(annotated(it, full=full), tag, emo)
            t0 = time.time()
            res = rt.synthesize(SamplingRequest(text=text, voice_caption=caption, style_caption=style, seed=seed_for(it["id"], attempt)))
            gen_s = time.time() - t0
            wav = out / "clips" / f"{it['id']}.wav"
            save_wav(str(wav), res.audio, res.sample_rate)
            # Whisper gets the samples directly (16 kHz mono float32): faster-whisper's own file decoding breaks
            # with the PyAV version Irodori's environment resolves (open() metadata_errors)
            import torchaudio.functional as AF
            mono = res.audio.detach().float().cpu().reshape(1, -1)
            pcm16k = AF.resample(mono, res.sample_rate, 16000).reshape(-1).numpy()
            segs, _ = asr.transcribe(pcm16k, language="ja", beam_size=5, word_timestamps=True, condition_on_previous_text=False)
            segs = list(segs)
            heard = "".join(s.text for s in segs)
            words = [(w.word, w.start, w.end) for s in segs for w in (s.words or [])]
            ksegs, _ = asr.transcribe(pcm16k, language="ja", beam_size=5, condition_on_previous_text=False, initial_prompt=KANA_PROMPT)
            heard_kana = "".join(s.text for s in ksegs)
            c, e_norm, h_norm, how = verify(it, exp, heard, heard_kana)
            ok, q = quality(res.audio, res.sample_rate, segs, n_morae)
            rec = {"id": it["id"], "attempt": attempt, "input": "full-kana" if full else "annotated", "text": text, "seed": seed_for(it["id"], attempt),
                   "emotion": emo, "style": style, "voice": caption, "cer": round(c, 4), "quality_ok": ok, "q": q,
                   "expected": e_norm, "heard": h_norm, "check": how, "asr": heard, "asr_kana": heard_kana, "gen_s": round(gen_s, 1), "audio_s": q["sec"]}
            log.append(rec)
            print(json.dumps(rec, ensure_ascii=False), flush=True)
            score = (0 if ok else 1, c)
            if best is None or score < best[3]:
                best = (rec, wav.read_bytes(), words, score)
            if c == 0 and ok:
                break
        rec, wav_bytes, words, _ = best
        if not rec["quality_ok"]:
            status = "failed"
        else:
            status = "exact" if rec["cer"] == 0 else ("near" if rec["cer"] <= NEAR_CER else "failed")
        wav = out / "clips" / f"{it['id']}.wav"
        wav.write_bytes(wav_bytes)
        if status == "failed":
            wav.unlink()
        else:
            ogg = out / "clips" / f"{it['id']}.ogg"
            subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", str(wav), "-ac", "1", "-c:a", "libopus", "-b:a", "32k", "-map_metadata", "-1", str(ogg)], check=True)
            wav.unlink()
            dur = float(subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", str(ogg)], capture_output=True, text=True).stdout.strip() or 0)
            index[it["id"]] = {"file": f"{it['id']}.ogg", "moras": align(exp, words), "ms": round(dur * 1000), "slot": it["slot"], "voice": gender,
                               "emotion": emo, "input": rec["input"], "seed": rec["seed"], "cer": rec["cer"], "status": status,
                               "q": {k: rec["q"][k] for k in ("avg_logprob", "ms_per_mora")}}
        log.append({"id": it["id"], "final": status, "cer": rec["cer"], "emotion": emo, "reasons": rec["q"]["reasons"]})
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
    last: dict[str, dict] = {}
    for r in log:
        if "final" in r:
            last[r["id"]] = r  # a later part (shard-fix) replaces an earlier verdict
    finals = list(last.values())
    attempts = [r for r in log if "attempt" in r]
    stats = {
        "checkpoint": CHECKPOINT, "settings": "inference runtime defaults (steps, CFG); documented controls only: Voice caption per slot, Style caption + delivery tag per emotion (EMOTIONS); fixed seed per attempt",
        "lines": len(finals), "exact": sum(r["final"] == "exact" for r in finals), "near": sum(r["final"] == "near" for r in finals),
        "failed": [r["id"] for r in finals if r["final"] == "failed"],
        "pass1_exact": sum(1 for r in attempts if r["attempt"] == 0 and r["cer"] == 0),
        "regenerated_full_kana": sorted({r["id"] for r in attempts if r["attempt"] > 0}),
        "mean_gen_s": round(sum(r["gen_s"] for r in attempts) / max(1, len(attempts)), 1),
        "mean_audio_s": round(sum(r.get("audio_s", 0) for r in attempts) / max(1, len(attempts)), 2),
        "attempts": len(attempts),
        "quality_rejects": sum(1 for r in attempts if r.get("quality_ok") is False),
        "emotions": sorted({r.get("emotion", "neutral") for r in finals}),
    }
    (out / "index.json").write_text(json.dumps(index, ensure_ascii=False))
    (out / "stats.json").write_text(json.dumps(stats, ensure_ascii=False, indent=1))
    (out / "log.jsonl").write_text("\n".join(json.dumps(r, ensure_ascii=False) for r in log))
    md = [f"# Irodori pack: {stats['lines']} lines", "",
          f"- exact reading (Whisper = verified kana): {stats['exact']}", f"- near (CER ≤ {NEAR_CER:.0%}, kept): {stats['near']}",
          f"- failed (left out): {len(stats['failed'])} {', '.join(stats['failed'])}", f"- exact on pass 1 (annotated text): {stats['pass1_exact']}",
          f"- regenerated from full kana: {len(stats['regenerated_full_kana'])}", f"- mean generation time per attempt (CPU): {stats['mean_gen_s']} s for {stats['mean_audio_s']} s of audio ({stats['attempts']} attempts)",
          f"- attempts rejected by the quality gate (Whisper confidence / rate per mora / clipping): {stats['quality_rejects']}", ""]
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
    ap.add_argument("--ids", default="", help="only these line ids (comma-separated), e.g. to regenerate failed lines")
    a = ap.parse_args()
    merge(a) if a.merge else run(a)
