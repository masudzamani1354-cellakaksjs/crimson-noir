#!/usr/bin/env python3
"""Single source of truth for Crimson Noir's voice set → app/assets/voice/voices.json.

12 age/gender slots + narrator + virtual idol. Engine order per slot (app side):
bundled clip → on-device VOICEVOX (if the slot's .vvm is on the phone) → Gemini TTS (optional, per slot) → phone TTS.

Every emotion resolves to a VOICEVOX style id plus prosody (speed / pitch / intonation / volume). When the
character has a NATIVE style for the emotion (e.g. 青山龍星 熱血 for "excited") that style is used with a milder
prosody; otherwise the base style gets the full prosody preset. Children's slots never get "sultry".

Base voices were chosen by measured median F0 (sandbox, same sentence, 2026-12-21) and character age:
  f_child ずんだもん 393 Hz · f_elem 東北きりたん 267 · f_teen 四国めたん 329 · f_young 九州そら 273 ·
  f_adult 中部つるぎ 240 · f_elder VOICEVOX Nemo 女声6 267 (lowered; no free native elderly female voice) ·
  m_child 満別花丸(ボーイ) 222 · m_elem 白上虎太郎 182 · m_teen 玄野武宏 143 · m_young 剣崎雌雄 149 ·
  m_adult 青山龍星 113 · m_elder ちび式じい 104 · narrator 雀松朱司 116 · idol 春歌ナナ 366.
Excluded on purpose: もち子さん (user's rule), No.7 (licence), any Hatsune Miku voice or clone.
"""
import json, os

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "..", "app", "assets", "voice", "voices.json")

# id, Persian label, prosody preset (speed, pitch, intonation, volume), DSP hint for the app (optional)
EMOTIONS = [
    ("neutral", "عادی", (1.00, 0.00, 1.00, 1.00), None),
    ("happy", "شاد", (1.07, 0.035, 1.30, 1.05), None),
    ("playful", "شیطون / عشوه‌گر", (1.00, 0.055, 1.45, 1.00), None),
    ("shy", "خجالتی", (0.92, 0.02, 0.80, 0.75), None),
    ("angry", "عصبانی", (1.12, -0.02, 1.50, 1.20), None),
    ("scared", "ترسیده", (1.15, 0.05, 0.90, 0.85), "tremble"),
    ("whisper", "پچ‌پچ", (0.95, 0.00, 0.90, 0.80), "breath"),
    ("sultry", "اغواگر", (0.86, -0.03, 0.90, 0.90), None),
    ("sad", "غمگین / گریان", (0.85, -0.03, 0.70, 0.85), "tremble"),
    ("excited", "هیجان‌زده", (1.20, 0.065, 1.60, 1.15), None),
    ("surprised", "شگفت‌زده", (1.10, 0.075, 1.70, 1.10), None),
    ("sarcastic", "طعنه‌آمیز", (0.95, -0.02, 1.60, 1.00), None),
    ("tired", "خسته", (0.80, -0.04, 0.60, 0.80), None),
    ("cold", "سرد / جدی", (0.95, -0.03, 0.55, 0.95), None),
    ("tsundere", "سوندره", (1.05, 0.02, 1.40, 1.10), None),
    ("tipsy", "مست", (0.85, 0.03, 1.80, 1.00), "wobble"),
    ("nervous", "مضطرب", (1.12, 0.03, 0.80, 0.85), "tremble"),
    ("smug", "از خود راضی", (0.95, -0.01, 1.35, 1.05), None),
]

AGES = [("child", "خردسال"), ("elem", "دبستانی"), ("teen", "دبیرستانی"), ("young", "جوان"), ("adult", "میانسال"), ("elder", "سالمند")]

# slot -> (speaker, vvm, base style, native styles {emotion: style id}, slot adjust (pitch, speed, intonation), gemini voice, dsp)
SLOTS = {
    "f_child": ("ずんだもん", "0.vvm", 3, {"playful": 1, "happy": 1, "tsundere": 7, "angry": 7, "whisper": 22, "shy": 38, "tired": 75, "tipsy": 75, "sad": 76, "scared": 76}, (0, 1.0, 1.0), None, None),
    "f_elem": ("東北きりたん", "21.vvm", 108, {}, (0, 1.0, 1.0), None, None),
    "f_teen": ("四国めたん", "0.vvm", 2, {"playful": 0, "happy": 0, "tsundere": 6, "angry": 6, "cold": 6, "sultry": 4, "whisper": 36, "shy": 37, "nervous": 37}, (0, 1.0, 1.0), "ja-jp-csagent-8", None),
    "f_young": ("九州そら", "2.vvm", 16, {"playful": 15, "happy": 15, "tsundere": 18, "angry": 18, "smug": 18, "sultry": 17, "whisper": 19}, (0, 1.0, 1.0), "ja-jp-assistant-4", None),
    "f_adult": ("中部つるぎ", "18.vvm", 94, {"angry": 95, "whisper": 96, "nervous": 97, "shy": 97, "scared": 97, "sad": 98, "tired": 98}, (0, 1.0, 1.0), "ja-jp-assistant-1", None),
    "f_elder": ("VOICEVOX Nemo 女声6", "n0.vvm", 10006, {}, (-0.10, 0.86, 0.80), "ja-jp-assistant-6", "aged"),
    "m_child": ("満別花丸", "14.vvm", 73, {}, (0.02, 1.0, 1.1), None, None),
    "m_elem": ("白上虎太郎", "9.vvm", 12, {"happy": 32, "excited": 32, "scared": 33, "nervous": 33, "shy": 33, "angry": 34, "tsundere": 34, "sad": 35}, (0, 1.0, 1.0), None, None),
    "m_teen": ("玄野武宏", "4.vvm", 11, {"happy": 39, "excited": 39, "angry": 40, "tsundere": 40, "sad": 41}, (0, 1.0, 1.0), "ja-jp-commercial-4", None),
    "m_young": ("剣崎雌雄", "4.vvm", 21, {}, (0, 1.0, 1.0), "ja-jp-tutor-4", None),
    "m_adult": ("青山龍星", "15.vvm", 13, {"excited": 81, "angry": 82, "cold": 82, "happy": 83, "sultry": 84, "sad": 85, "whisper": 86}, (0, 1.0, 1.0), "ja-jp-techagent-4", None),
    "m_elder": ("ちび式じい", "10.vvm", 42, {}, (0, 0.95, 1.0), "ja-jp-podcaster-7", None),
}
SPECIAL = {
    "narrator": ("雀松朱司", "12.vvm", 52, {}, (0, 1.0, 1.0), "ja-jp-storyteller-5", None, "راوی"),
    "idol": ("春歌ナナ", "13.vvm", 54, {}, (0.02, 1.03, 1.25), "ja-jp-commercial-3", "idol", "آیدل مجازی"),
}
# Character credits, as the VOICEVOX terms ask ("VOICEVOX:Name"). Nemo voices: "VOICEVOX Nemo".
def credit(name):
    return "VOICEVOX Nemo" if name.startswith("VOICEVOX Nemo") else f"VOICEVOX:{name}"

ON_DEVICE_BUNDLED = ["0.vvm", "15.vvm"]  # shipped inside the APK (see .github/workflows/build-apk.yml)
VVM_URL = "https://github.com/VOICEVOX/voicevox_vvm/releases/download/0.17.1/{vvm}"
ADULT_ONLY = {"sultry"}
_SP = json.load(open("/workspace/tools/voicevox/speakers.json")) if os.path.exists("/workspace/tools/voicevox/speakers.json") else []
STYLE_VVM = {}
for _c in _SP:
    if not _c["vvm"].startswith("s"):
        for _n, _i in _c["styles"]: STYLE_VVM.setdefault(_i, _c["vvm"])


def resolve(slot, emotion):
    speaker, vvm, base, native, adj, _g, _d = SLOTS.get(slot) or SPECIAL[slot][:7]
    sp, pi, it, vo = next(e[2] for e in EMOTIONS if e[0] == emotion)
    if emotion in native:
        style = native[emotion]
        # native style already carries the emotion: keep only a third of the prosody push
        sp, pi, it, vo = 1 + (sp - 1) / 3, pi / 3, 1 + (it - 1) / 3, 1 + (vo - 1) / 3
    else:
        style = base
        # QA (faster-whisper): a strong pitch-contour push on a voice without that native style (ちび式じい angry:
        # intonation 1.5) became unintelligible (73 % CER); cap it so emotion never costs the words.
        it = min(it, 1.3)
        sp = min(sp, 1.1)
    return {"style": style, "vvm": STYLE_VVM.get(style, vvm), "speed": round(sp * adj[1], 3), "pitch": round(pi + adj[0], 3), "intonation": round(it * adj[2], 3), "volume": round(vo, 3), "native": emotion in native}


def main():
    slots = []
    for sid, (speaker, vvm, base, native, adj, gem, dsp) in SLOTS.items():
        g, a = sid.split("_")
        slots.append({"id": sid, "gender": g, "age": a, "speaker": speaker, "credit": credit(speaker), "vvm": vvm, "base_style": base,
                      "gemini_voice": gem, "dsp": dsp,
                      "emotions": {e[0]: resolve(sid, e[0]) for e in EMOTIONS if not (a in ("child", "elem") and e[0] in ADULT_ONLY)}})
    for sid, (speaker, vvm, base, native, adj, gem, dsp, fa) in SPECIAL.items():
        slots.append({"id": sid, "gender": "f" if sid == "idol" else "m", "age": "special", "label_fa": fa, "speaker": speaker, "credit": credit(speaker),
                      "vvm": vvm, "base_style": base, "gemini_voice": gem, "dsp": dsp,
                      "emotions": {e[0]: resolve(sid, e[0]) for e in EMOTIONS}})
    out = {
        "version": 1,
        "emotions": [{"id": e[0], "fa": e[1], "dsp": e[3]} for e in EMOTIONS],
        "ages": [{"id": a, "fa": f} for a, f in AGES],
        "genders": [{"id": "f", "fa": "مؤنث"}, {"id": "m", "fa": "مذکر"}],
        "slots": slots,
        "on_device_bundled": ON_DEVICE_BUNDLED,
        "vvm_url": VVM_URL,
        "vvm_sizes_mb": {},
    }
    vdir = "/workspace/tools/voicevox/voicevox_core/models/vvms"
    for s in slots:
        p = os.path.join(vdir, s["vvm"])
        if os.path.exists(p): out["vvm_sizes_mb"][s["vvm"]] = round(os.path.getsize(p) / 1e6)
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    json.dump(out, open(OUT, "w"), ensure_ascii=False, indent=1)
    print("wrote", OUT, len(slots), "slots", len(EMOTIONS), "emotions")


if __name__ == "__main__":
    main()
