#!/usr/bin/env python3
"""Objective voice QA for Crimson Noir (nobody on the team can listen to the clips).

  python3 voice_qa.py decode  OUT.json [start] [count]  → decode bundled clips with ffmpeg: duration, sample rate,
                                                          codec/container, silence (RMS, voiced share), clipping
  python3 voice_qa.py sample  OUT.json                  → pick the ASR sample (≥60 clips across voices, emotions,
                                                          effects, phrasebook, grammar, dialogues)
  python3 voice_qa.py asr     LIST.json OUT.json [start] [count]
                                                        → faster-whisper (small, CPU int8) transcripts; CER vs the
                                                          expected kana, both normalised to hiragana (pykakasi)
  python3 voice_qa.py report  OUT.md decode.json asr.json...  → tables (per voice / emotion / effect / set)

CER = Levenshtein(expected kana, heard kana) / len(expected). Unintelligible: CER > 25 %.
"""
import glob, json, math, os, re, subprocess, sys, unicodedata
from collections import defaultdict

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
AUDIO = os.path.join(ROOT, "app", "assets", "audio")


def pcm16k(path):
    import numpy as np
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-f", "s16le", "-ac", "1", "-ar", "16000", "-"], capture_output=True, check=True).stdout
    return np.frombuffer(raw, dtype=np.int16).astype("float32") / 32768.0


def probe(path):
    j = json.loads(subprocess.run(["ffprobe", "-v", "error", "-show_streams", "-show_format", "-of", "json", path], capture_output=True, check=True).stdout)
    s = j["streams"][0]
    return {"codec": s.get("codec_name"), "rate": int(s.get("sample_rate", 0)), "channels": s.get("channels"), "format": j["format"].get("format_name"),
            "dur": float(j["format"].get("duration") or s.get("duration") or 0)}


def decode_one(path):
    import numpy as np
    out = {"file": os.path.relpath(path, AUDIO)}
    try:
        out.update(probe(path))
        x = pcm16k(path)
        out["samples"] = int(len(x))
        out["rms"] = float(np.sqrt(np.mean(x * x))) if len(x) else 0.0
        out["peak"] = float(np.max(np.abs(x))) if len(x) else 0.0
        out["clip_share"] = float(np.mean(np.abs(x) >= 0.999)) if len(x) else 0.0
        fr = x[: len(x) // 320 * 320].reshape(-1, 320) if len(x) >= 320 else x.reshape(1, -1)
        e = np.sqrt(np.mean(fr * fr, axis=1))
        out["voiced_share"] = float(np.mean(e > 0.01))
        out["ok"] = out["dur"] > 0.15 and out["rms"] > 0.003 and out["voiced_share"] > 0.05 and out["clip_share"] < 0.001
    except Exception as ex:  # noqa: BLE001
        out["ok"] = False
        out["error"] = str(ex)[:200]
    return out


def cmd_decode(outp, start=0, count=10**9):
    files = sorted(glob.glob(os.path.join(AUDIO, "*", "*.webm")) + glob.glob(os.path.join(AUDIO, "*", "*.ogg")))
    files = files[start : start + count]
    res = json.load(open(outp)) if os.path.exists(outp) else {}
    from concurrent.futures import ThreadPoolExecutor
    todo = [f for f in files if os.path.relpath(f, AUDIO) not in res]
    with ThreadPoolExecutor(4) as ex:
        for r in ex.map(decode_one, todo):
            res[r["file"]] = r
    json.dump(res, open(outp, "w"), ensure_ascii=False)
    print(len(res), "decoded;", sum(1 for r in res.values() if not r.get("ok")), "flagged")


# ───────────────────────────── ASR

_kks = None


_DIG = ["", "いち", "に", "さん", "よん", "ご", "ろく", "なな", "はち", "きゅう"]
_LATIN = {"wi-fi": "わいふぁい", "wifi": "わいふぁい", "sim": "しむ", "atm": "えーてぃーえむ", "ai": "えーあい", "%": "ぱーせんと"}


def num_kana(n):
    """Arabic number → kana (so ASR digits compare with the expected reading); simple, up to 9999万."""
    n = int(n)
    if n == 0:
        return "ぜろ"
    out = ""
    if n >= 10000:
        out += num_kana(n // 10000) + "まん"
        n %= 10000
    for unit, name, special in ((1000, "せん", {3: "さんぜん", 8: "はっせん"}), (100, "ひゃく", {3: "さんびゃく", 6: "ろっぴゃく", 8: "はっぴゃく"}), (10, "じゅう", {})):
        d = n // unit
        if d:
            out += special.get(d) or ((_DIG[d] if d > 1 else "") + name)
        n %= unit
    return out + _DIG[n]


def to_kana(s):
    global _kks
    if _kks is None:
        import pykakasi
        _kks = pykakasi.kakasi()
    s = unicodedata.normalize("NFKC", s)
    s = s.replace("今日は", "きょうは")
    for k, v in _LATIN.items():
        s = re.sub(re.escape(k), v, s, flags=re.I)
    s = re.sub(r"\d+", lambda m: num_kana(m.group()), s)
    h = "".join(t["hira"] for t in _kks.convert(s))
    return norm_kana(h)


_VOWEL_OF = {}
for _row in ("あかさたなはまやらわがざだばぱ", "いきしちにひみりぎじぢびぴ", "うくすつぬふむゆるぐずづぶぷ", "えけせてねへめれげぜでべぺ", "おこそとのほもよろをごぞどぼぽ"):
    for _c in _row:
        _VOWEL_OF[_c] = _row[0]


def norm_kana(s):
    s = unicodedata.normalize("NFKC", s)
    # an interjection glottal stop (えっ！, あっ) is often left unwritten by transcripts: not a pronunciation error
    s = re.sub(r"っ(?=[、。！？!?…\s]|$)", "", s)
    s = re.sub(r"(?<=[あいうえおアイウエオ])っ", "", s)
    s = "".join(chr(ord(c) - 0x60) if "ァ" <= c <= "ヶ" else c for c in s)
    s = re.sub(r"[^\u3041-\u3096ー]", "", s)
    # spelling-level equivalences that are not pronunciation errors
    s = s.replace("ぢ", "じ").replace("づ", "ず")
    s = re.sub(r"(?<=[おこそとのほもよろごぞどぼぽょ])う", "ー", s)  # おう → oo
    s = re.sub(r"(?<=[えけせてねへめれげぜでべぺ])い", "ー", s)  # えい → ee
    s = s.replace("を", "お")
    # a vowel kana repeating the previous mora's vowel is a long vowel (へえ = へー, おかあさん = おかーさん)
    out = []
    last_v = None  # vowel of the last real mora (a run of ー keeps it: うわあああ = うわー)
    for ch in s:
        if ch in "あいうえお" and out and last_v == _VOWEL_OF[ch]:
            out.append("ー")
            continue
        out.append(ch)
        if ch != "ー":
            last_v = _VOWEL_OF.get(ch)
    s = "".join(out)
    s = re.sub("[ぁぃぅぇぉ]", "ー", s)  # いやぁ = いやー
    s = re.sub("ー+", "ー", s)
    return s


def lev(a, b):
    prev = list(range(len(b) + 1))
    for i in range(1, len(a) + 1):
        cur = [i] + [0] * len(b)
        for j in range(1, len(b) + 1):
            cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] != b[j - 1]))
        prev = cur
    return prev[-1]


def cer(expected_kana, heard_text):
    e = norm_kana(expected_kana)
    h = to_kana(heard_text)
    # particles: the expected kana is written は/へ, speech says わ/え — accept either
    return (min(lev(e, h), lev(e.replace("は", "わ").replace("へ", "え"), h)) / max(1, len(e))), e, h


def cmd_asr(listp, outp, start=0, count=10**9):
    from faster_whisper import WhisperModel
    items = json.load(open(listp))[start : start + count]
    res = json.load(open(outp)) if os.path.exists(outp) else {}
    m = WhisperModel(os.environ.get("CN_ASR_MODEL", "small"), device="cpu", compute_type="int8", download_root="/tmp/whisper", cpu_threads=2)
    for it in items:
        if it["id"] in res:
            continue
        segs, _ = m.transcribe(pcm16k(it["path"]), language="ja", beam_size=int(os.environ.get("CN_ASR_BEAM", "1")), vad_filter=False, condition_on_previous_text=False)
        text = "".join(s.text for s in segs).strip()
        c, e, h = cer(it["kana"], text)
        res[it["id"]] = {**it, "heard": text, "heard_kana": h, "expected_kana": e, "cer": round(c, 4)}
        json.dump(res, open(outp, "w"), ensure_ascii=False, indent=0)
        print(f"{it['id']}\t{c:.2f}\t{text}", flush=True)


def cmd_report(outp, decodep, *asrps):
    lines = []
    if decodep and os.path.exists(decodep):
        d = json.load(open(decodep))
        by = defaultdict(list)
        for r in d.values():
            by[r["file"].split("/")[0]].append(r)
        lines += ["### Decode check (ffmpeg, every bundled clip)", "", "| set | clips | flagged | codec / container | rate (Hz, Opus decodes at 48k) | duration min–max (s) | mean RMS | max peak | clipped samples |", "|---|---|---|---|---|---|---|---|---|"]
        for k, rs in sorted(by.items()):
            fl = [r for r in rs if not r.get("ok")]
            codecs = sorted({f"{r.get('codec')}/{r.get('format')}" for r in rs})
            rates = sorted({r.get("rate") for r in rs})
            durs = [r.get("dur", 0) for r in rs]
            lines.append(f"| {k} | {len(rs)} | {len(fl)} | {', '.join(codecs)} | {', '.join(map(str, rates))} | {min(durs):.2f}–{max(durs):.2f} | {sum(r.get('rms', 0) for r in rs) / len(rs):.3f} | {max(r.get('peak', 0) for r in rs):.3f} | {sum(r.get('clip_share', 0) for r in rs):.5f} |")
        flagged = [r for r in d.values() if not r.get("ok")]
        if flagged:
            lines += ["", "Flagged: " + ", ".join(f"{r['file']} ({r.get('error') or 'rms %.3f voiced %.2f clip %.4f' % (r.get('rms', 0), r.get('voiced_share', 0), r.get('clip_share', 0))})" for r in flagged[:30])]
        lines.append("")
    allr = {}
    for p in asrps:
        if os.path.exists(p):
            allr.update(json.load(open(p)))
    for r in allr.values():  # rescore with the current normaliser
        c, e, h = cer(r["kana"], r["heard"])
        r.update(cer=round(c, 4), expected_kana=e, heard_kana=h)
    if allr:
        def table(title, key):
            g = defaultdict(list)
            for r in allr.values():
                g[key(r)].append(r["cer"])
            out = [f"### CER by {title}", "", f"| {title} | clips | mean CER | worst | status |", "|---|---|---|---|---|"]
            for k, v in sorted(g.items(), key=lambda kv: -sum(kv[1]) / len(kv[1])):
                mean = sum(v) / len(v)
                out.append(f"| {k} | {len(v)} | {mean * 100:.1f}% | {max(v) * 100:.0f}% | {'UNINTELLIGIBLE' if mean > 0.25 else 'ok'} |")
            return out + [""]
        allc = [r["cer"] for r in allr.values()]
        lines += [f"### ASR (faster-whisper small, CPU int8): {len(allr)} clips, mean CER {sum(allc) / len(allc) * 100:.1f}%, median {sorted(allc)[len(allc) // 2] * 100:.1f}%", ""]
        lines += table("set", lambda r: r["set"])
        lines += table("voice", lambda r: r["slot"])
        lines += table("emotion", lambda r: r["emotion"])
        lines += table("effect", lambda r: r.get("effect") or "none")
        worst = sorted(allr.values(), key=lambda r: -r["cer"])[:12]
        lines += ["### Worst clips", "", "| clip | CER | expected | heard |", "|---|---|---|---|"]
        lines += [f"| {r['id']} | {r['cer'] * 100:.0f}% | {r['expected_kana']} | {r['heard']} |" for r in worst]
        lines.append("")
    open(outp, "w").write("\n".join(lines))
    print("\n".join(lines))


if __name__ == "__main__":
    c = sys.argv[1]
    a = sys.argv[2:]
    if c == "decode":
        cmd_decode(a[0], *(int(x) for x in a[1:]))
    elif c == "asr":
        cmd_asr(a[0], a[1], *(int(x) for x in a[2:]))
    elif c == "report":
        cmd_report(*a)
