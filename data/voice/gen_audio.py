#!/usr/bin/env python3
"""Pre-voice Crimson Noir's fixed content with VOICEVOX CORE (sandbox only; the APK just plays the clips).

Input: a jobs JSON list, each {id, ja, kana, slot, emotion, effect?, out} where
  ja/kana  — the sentence and its VERIFIED reading (hiragana; checked by app/test/tool_readings_test.dart)
  slot     — voice slot from app/assets/voice/voices.json; emotion — one of its emotions
  effect   — optional effect id from app/lib/audio/dsp/effects.dart (rendered by the same Dart code)
  out      — output path without extension; writes <out>.ogg (Opus 18 kbps mono in Ogg: Android's documented Opus extractor container) and adds timing to the index

Reading safety: OpenJTalk's own reading (from the AudioQuery moras) is compared with the verified kana. When
they differ (e.g. 何時 read いつ where なんじ is meant), the clip is synthesised from the kana text instead, so
the audio always says the verified reading. Each clip's mora timings (ms) are saved for karaoke highlighting.

Usage: python3 gen_audio.py jobs.json index_out.json [--workers 1]
"""
import json, os, re, subprocess, sys, tempfile, time
sys.path.append("/workspace/tools/voicevox")  # vv.py (append: the local voicevox_core/ dir must not shadow the wheel)
import vv  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
VOICES = json.load(open(os.path.join(HERE, "..", "..", "app", "assets", "voice", "voices.json")))
SLOTS = {s["id"]: s for s in VOICES["slots"]}
EMO_DSP = {e["id"]: e["dsp"] for e in VOICES["emotions"]}
FX = os.environ.get("CN_RENDER_FX", "/tmp/render_fx")
# Per-clip intelligibility fixes found by voice_qa.py (EMOTION v2): {clip id: {"speed": multiplier, "set": {param: value}}}.
# "speed" scales that one line's tempo; "say" is the phrasing synthesised (same words and reading); "set" replaces final prosody values (speed/pitch/intonation/volume/pause) for
# that line only, always on the slot's own style and kept inside the listening limits (pitch ±0.12, speed 0.85–1.20).
# The slot's voice and emotion mapping stay as in voices.json.
_OVR_P = os.path.join(HERE, "clip_overrides.json")
OVERRIDES = json.load(open(_OVR_P)) if os.path.exists(_OVR_P) else {}

KATA = {chr(c): chr(c - 0x60) for c in range(0x30A1, 0x30F7)}


def hira(s):
    return "".join(KATA.get(ch, ch) for ch in s)


ROW = {}
for row, cons in [("あいうえお", ""), ("かきくけこ", "k"), ("がぎぐげご", "g"), ("さしすせそ", "s"), ("ざじずぜぞ", "z"), ("たちつてと", "t"), ("だぢづでど", "d"),
                  ("なにぬねの", "n"), ("はひふへほ", "h"), ("ばびぶべぼ", "b"), ("ぱぴぷぺぽ", "p"), ("まみむめも", "m"), ("らりるれろ", "r"), ("ぁぃぅぇぉ", "")]:
    for ch, v in zip(row, "aiueo"):
        ROW[ch] = v
for ch, v in zip("やゆよゃゅょわを", "auoauoao"):
    ROW[ch] = v


def vowels(kana):
    """Vowel skeleton of a kana string (long-vowel/particle insensitive): compare by mora vowels only."""
    out = []
    for ch in hira(kana):
        if ch in "ゃゅょぁぃぅぇぉ" and out:
            out[-1] = ROW[ch]
        elif ch == "ー" and out:
            out.append(out[-1])
        elif ch == "ん":
            out.append("N")
        elif ch == "っ":
            out.append("Q")
        elif ch in ROW:
            out.append(ROW[ch])
    s = "".join(out)
    # う after o / い after e are long vowels in speech (おう = oo, えい = ee)
    return s.replace("ou", "oo").replace("ei", "ee").replace("uu", "uu")


def query_vowels(q):
    out = []
    for ap in q.accent_phrases:
        for m in ap.moras:
            v = m["vowel"] if isinstance(m, dict) else m.vowel
            out.append({"N": "N", "cl": "Q"}.get(v, v.lower() if v not in ("pau",) else ""))
    return "".join(out).replace("ou", "oo").replace("ei", "ee")


def timings(q):
    """[[mora text, start ms, end ms], ...] in the final audio."""
    sp = q.speed_scale
    t = q.pre_phoneme_length / sp
    out = []
    for ap in q.accent_phrases:
        for m in ap.moras:
            g = (lambda k: m[k]) if isinstance(m, dict) else (lambda k: getattr(m, k))
            d = ((g("consonant_length") or 0) + g("vowel_length")) / sp
            out.append([g("text"), round(t * 1000), round((t + d) * 1000)])
            t += d
        pm = ap.pause_mora
        if pm:
            t += (pm["vowel_length"] if isinstance(pm, dict) else pm.vowel_length) / sp
    return out


def scale_pauses(q, k):
    """EMOTION v2: lengthen/shorten the pauses at punctuation (pause_mora) per emotion; 1 = unchanged."""
    if k == 1:
        return
    for ap in q.accent_phrases:
        pm = ap.pause_mora
        if pm is None:
            continue
        if isinstance(pm, dict):
            pm["vowel_length"] *= k
        else:
            pm.vowel_length *= k


def synth(job):
    slot = SLOTS[job["slot"]]
    e = slot["emotions"].get(job["emotion"]) or slot["emotions"]["neutral"]
    style = e["style"]
    s = vv.syn()
    vv.ensure(style)
    # an override may phrase the line for synthesis ("say": same words and reading, e.g. an extra comma for a breath)
    text = OVERRIDES.get(job.get("id"), {}).get("say") or job["ja"]
    q = s.create_audio_query(text, style)
    # Three readings: the intended kana (hand-written or AI), the romaji engine's, OpenJTalk's (what VOICEVOX
    # would say). Majority wins; the app's romaji always comes from the engine.
    used = "ja"
    oj = query_vowels(q)
    given = vowels(job["kana"]) if job.get("kana") else None
    eng = vowels(job["engine_kana"]) if job.get("engine_kana") else None
    if given and given != oj:
        if eng and eng == oj:
            used = "ja"  # engine and OpenJTalk agree: the intended kana was wrong
        elif eng is None or eng == given:
            kq = s.create_audio_query(job["kana"], style)
            if vowels(job["kana"]) == query_vowels(kq):
                q, used = kq, "kana"
            else:
                used = "ja?"
        else:
            used = "ja?"  # all three differ: keep OpenJTalk's reading, flagged in the index
    ov = OVERRIDES.get(job.get("id"), {})
    st = ov.get("set", {})
    sp = st.get("speed", e["speed"] * job.get("speed", 1.0) * ov.get("speed", 1.0))
    q.speed_scale = min(max(sp, 0.85), 1.20) if (ov or st) else sp
    q.pitch_scale = min(max(st.get("pitch", e["pitch"]), -0.12), 0.12)
    q.intonation_scale = st.get("intonation", e["intonation"])
    q.volume_scale = st.get("volume", e["volume"])
    scale_pauses(q, st.get("pause", e.get("pause", 1.0)))
    q.pre_phoneme_length = 0.05
    q.post_phoneme_length = 0.12
    q.output_sampling_rate = 24000
    wav = s.synthesis(q, style)
    return wav, timings(q), used


# Effects that change the speech length (mirrors VoiceEffect.timeScale in app/lib/audio/dsp/effects.dart): the
# karaoke mora timings are scaled the same way so the highlight follows the stretched audio.
FX_TIME = {"giant": 1.12, "tiny": 0.92, "glitch": 1.2}


def run_fx(wav_path, chain):
    for fx in chain:
        tmp = wav_path + ".fx.wav"
        subprocess.run([FX, fx, wav_path, tmp], check=True)
        os.replace(tmp, wav_path)


def main():
    jobs = json.load(open(sys.argv[1]))
    index_path = sys.argv[2]
    index = json.load(open(index_path)) if os.path.exists(index_path) else {}
    t0 = time.time()
    done = 0
    for j in jobs:
        out = j["out"] + ".ogg"
        if (os.path.exists(out) or os.path.exists(j["out"] + ".webm")) and j["id"] in index:
            continue
        os.makedirs(os.path.dirname(out), exist_ok=True)
        try:
            wav, tm, used = synth(j)
        except Exception as ex:  # noqa: BLE001
            print("FAIL", j["id"], ex, flush=True)
            continue
        with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as f:
            f.write(wav)
            w = f.name
        chain = []
        slot = SLOTS[j["slot"]]
        if slot.get("dsp"):
            chain.append("emotion:" + slot["dsp"])
        if EMO_DSP.get(j["emotion"]) and not j.get("effect"):
            chain.append("emotion:" + EMO_DSP[j["emotion"]])
        if j.get("effect"):
            chain.append(j["effect"])
        if chain:
            run_fx(w, chain)
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", w, "-ac", "1", "-c:a", "libopus", "-b:a", "18k", "-application", "voip", out], check=True)
        # effects may add a reverb tail: total length from the rendered file
        dur = int(os.path.getsize(w) - 44) // 2 / 24000
        os.unlink(w)
        k = FX_TIME.get(j.get("effect") or "", 1.0)
        if k != 1.0:
            tm = [[m, round(a * k), round(b * k)] for m, a, b in tm]
        index[j["id"]] = {"file": os.path.relpath(out, os.path.dirname(index_path)), "moras": tm, "ms": round(dur * 1000), "read": used,
                          "slot": j["slot"], "emotion": j["emotion"], "effect": j.get("effect") or None}
        done += 1
        if done % 20 == 0:
            json.dump(index, open(index_path, "w"), ensure_ascii=False)
            print(f"{done} clips, {time.time() - t0:.0f}s", flush=True)
    json.dump(index, open(index_path, "w"), ensure_ascii=False)
    print(f"DONE {done} new clips in {time.time() - t0:.0f}s; index has {len(index)}", flush=True)


if __name__ == "__main__":
    main()
