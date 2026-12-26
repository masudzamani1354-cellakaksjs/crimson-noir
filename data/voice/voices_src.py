#!/usr/bin/env python3
"""Single source of truth for Crimson Noir's voice set → app/assets/voice/voices.json.

12 age/gender slots + narrator + virtual idol. Engine order per slot (app side):
bundled clip → on-device VOICEVOX (if the slot's .vvm is on the phone) → Gemini TTS (optional, per slot) → phone TTS.

Every emotion resolves to a VOICEVOX style id plus prosody (speed / pitch / intonation / volume). When the
character has a NATIVE style for the emotion (e.g. 青山龍星 熱血 for "excited") that style is used with a milder
prosody; otherwise the base style gets the full prosody preset. "sultry" exists only on officially adult speakers
(OFFICIAL_ADULT below); every other slot, children and teens included, never gets it.

Base voices were chosen by measured median F0 (sandbox, same sentence, 2026-12-21) and character age:
  f_child ずんだもん 393 Hz · f_elem 東北きりたん 267 · f_teen 四国めたん 329 · f_young 九州そら 273 ·
  f_adult 中部つるぎ 240 · f_elder VOICEVOX Nemo 女声6 267 (lowered; no free native elderly female voice) ·
  m_child 満別花丸(ボーイ) 222 · m_elem 白上虎太郎 182 · m_teen 玄野武宏 143 · m_young 剣崎雌雄 149 ·
  m_adult 青山龍星 113 · m_elder ちび式じい 104 · narrator 雀松朱司 116 · idol 冥鳴ひまり (was 春歌ナナ 366, too childlike).
Excluded on purpose: もち子さん (user's rule), No.7 (licence), any Hatsune Miku voice or clone.
"""
import json, os

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "..", "app", "assets", "voice", "voices.json")

# id, Persian label, prosody preset (speed, pitch, intonation, volume, pause scale), DSP hint for the app (optional).
# EMOTION v2 (2026-12-21): presets are deliberately subtle (natural, not robotic): pitch within ±0.06, speed 0.86–1.15,
# intonation never below 0.75 (no flat monotone). "pause" scales the pauses at punctuation (、。！？): sad, sultry,
# tired and shy linger; angry and excited clip them. Neutral is exactly the v1 neutral, so neutral clips do not change.
EMOTIONS = [
    ("neutral", "عادی", (1.00, 0.00, 1.00, 1.00, 1.00), None),
    ("happy", "شاد", (1.06, 0.030, 1.25, 1.05, 0.90), None),
    ("playful", "شیطون / بازیگوش", (1.00, 0.040, 1.35, 1.00, 1.00), None),
    ("shy", "خجالتی", (0.93, 0.010, 0.85, 0.80, 1.30), None),
    ("angry", "عصبانی", (1.08, -0.010, 1.35, 1.15, 0.80), None),
    ("scared", "ترسیده", (1.10, 0.040, 0.90, 0.85, 1.20), "tremble"),
    ("whisper", "پچ‌پچ", (0.95, 0.00, 0.90, 0.85, 1.20), "breath"),
    ("sultry", "اغواگر", (0.88, -0.030, 1.10, 0.90, 1.40), None),
    ("sad", "غمگین / گریان", (0.88, -0.030, 0.80, 0.85, 1.50), "tremble"),
    ("excited", "هیجان‌زده", (1.15, 0.050, 1.45, 1.12, 0.80), None),
    ("surprised", "شگفت‌زده", (1.08, 0.060, 1.50, 1.10, 1.00), None),
    ("sarcastic", "طعنه‌آمیز", (0.95, -0.020, 1.45, 1.00, 1.20), None),
    ("tired", "خسته", (0.86, -0.040, 0.80, 0.80, 1.50), None),
    ("cold", "سرد / جدی", (0.96, -0.030, 0.75, 0.95, 1.10), None),
    ("tsundere", "سوندره", (1.05, 0.020, 1.35, 1.10, 0.90), None),
    ("tipsy", "مست", (0.88, 0.020, 1.50, 1.00, 1.40), "wobble"),
    ("nervous", "مضطرب", (1.10, 0.020, 0.85, 0.85, 1.20), "tremble"),
    ("smug", "از خود راضی", (0.95, -0.010, 1.30, 1.05, 1.10), None),
]

# Preview sentence per emotion (voice picker): the same sentences as the CER matrix, so every slot × emotion has a
# bundled, intelligibility-checked preview clip (app/assets/audio/pv/pv.<slot>.<emotion>.ogg, index_preview.json).
PREVIEW = {
    "neutral": ("これは日本語の練習です。", "これはにほんごのれんしゅうです"),
    "happy": ("やった、テストに合格したよ！", "やった、てすとにごうかくしたよ"),
    "playful": ("ねえ、ちょっとだけ遊ぼうよ。", "ねえ、ちょっとだけあそぼうよ"),
    "shy": ("あの、手をつないでもいい？", "あの、てをつないでもいい"),
    "angry": ("ふざけるな、もう二度と来るな！", "ふざけるな、もうにどとくるな"),
    "scared": ("誰かいるの？怖いよ。", "だれかいるの、こわいよ"),
    "whisper": ("静かに、先生が来るよ。", "しずかに、せんせいがくるよ"),
    "sultry": ("今夜は、ずっとそばにいて。", "こんやは、ずっとそばにいて"),
    "sad": ("ごめんね、もう会えないんだ。", "ごめんね、もうあえないんだ"),
    "excited": ("すごい、本当に始まるんだ！", "すごい、ほんとうにはじまるんだ"),
    "surprised": ("えっ、本当に？信じられない！", "えっ、ほんとうに、しんじられない"),
    "sarcastic": ("へえ、それはすごいですね。", "へえ、それはすごいですね"),
    "tired": ("もう疲れた、少し休みたい。", "もうつかれた、すこしやすみたい"),
    "cold": ("用がないなら、帰ってください。", "ようがないなら、かえってください"),
    "tsundere": ("別に、あんたのためじゃないから。", "べつに、あんたのためじゃないから"),
    "tipsy": ("もう一杯だけ、飲もうよ。", "もういっぱいだけ、のもうよ"),
    "nervous": ("大丈夫かな、うまく話せるかな。", "だいじょうぶかな、うまくはなせるかな"),
    "smug": ("ふふ、私の勝ちだね。", "ふふ、わたしのかちだね"),
}

AGES = [("child", "خردسال"), ("elem", "صدای زیر و روشن"), ("teen", "صدای روشن و جوان"), ("young", "جوان"), ("adult", "میانسال"), ("elder", "سالمند")]

# slot -> (speaker, vvm, base style, native styles {emotion: style id}, slot adjust (pitch, speed, intonation), gemini voice, dsp)
SLOTS = {
    "f_child": ("ずんだもん", "0.vvm", 3, {"playful": 1, "tsundere": 7, "angry": 7, "smug": 7, "whisper": 22, "shy": 38, "tired": 75, "tipsy": 75, "sad": 76}, (0, 1.0, 1.0), None, None),
    "f_elem": ("東北きりたん", "21.vvm", 108, {}, (0, 1.0, 1.0), None, None),
    "f_teen": ("四国めたん", "0.vvm", 2, {"playful": 0, "sultry": 4, "tsundere": 6, "angry": 6, "cold": 6, "whisper": 36, "shy": 37, "nervous": 37, "scared": 37}, (0, 1.0, 1.0), "ja-jp-csagent-8", None),
    "f_young": ("九州そら", "2.vvm", 16, {"happy": 15, "playful": 15, "sultry": 17, "tsundere": 18, "angry": 18, "cold": 18, "smug": 18, "whisper": 19}, (0, 1.0, 1.0), "ja-jp-assistant-4", None),
    "f_adult": ("中部つるぎ", "18.vvm", 94, {"angry": 95, "whisper": 96, "shy": 97, "nervous": 97, "scared": 97, "sad": 98, "tired": 98}, (0, 1.0, 1.0), "ja-jp-assistant-1", None),
    "f_elder": ("VOICEVOX Nemo 女声6", "n0.vvm", 10006, {}, (-0.10, 0.86, 0.80), "ja-jp-assistant-6", "aged"),
    "m_child": ("満別花丸", "14.vvm", 73, {"whisper": 71}, (0.02, 1.0, 1.1), None, None),
    "m_elem": ("白上虎太郎", "9.vvm", 12, {"happy": 32, "excited": 32, "playful": 32, "scared": 33, "nervous": 33, "shy": 33, "angry": 34, "tsundere": 34, "sad": 35}, (0, 1.0, 1.0), None, None),
    "m_teen": ("玄野武宏", "4.vvm", 11, {"happy": 39, "excited": 39, "angry": 40, "tsundere": 40, "sarcastic": 40, "sad": 41}, (0, 1.0, 1.0), "ja-jp-commercial-4", None),
    "m_young": ("剣崎雌雄", "4.vvm", 21, {}, (0, 1.0, 1.0), "ja-jp-tutor-4", None),
    "m_adult": ("青山龍星", "15.vvm", 13, {"excited": 81, "angry": 82, "cold": 82, "happy": 83, "sultry": 84, "sad": 85, "tired": 85, "whisper": 86}, (0, 1.0, 1.0), "ja-jp-techagent-4", None),
    "m_elder": ("ちび式じい", "10.vvm", 42, {}, (0, 0.95, 1.0), "ja-jp-podcaster-7", None),
}
SPECIAL = {
    "narrator": ("雀松朱司", "12.vvm", 52, {}, (0, 1.0, 1.0), "ja-jp-storyteller-5", None, "راوی"),
    # 2026-12-25 (user: the old 春歌ナナ idol sounded like a toddler): mature, calm, clear 冥鳴ひまり, no DSP.
    # Its pre-rendered previews were removed (the app synthesises them on device / online).
    "idol": ("冥鳴ひまり", "1.vvm", 14, {}, (-0.01, 1.0, 1.0), "ja-jp-commercial-3", None, "آیدل مجازی"),
}
# Character credits, as the VOICEVOX terms ask ("VOICEVOX:Name"). Nemo voices: "VOICEVOX Nemo".
def credit(name):
    return "VOICEVOX Nemo" if name.startswith("VOICEVOX Nemo") else f"VOICEVOX:{name}"

ON_DEVICE_BUNDLED = ["0.vvm", "15.vvm"]  # shipped inside the APK (see .github/workflows/build-apk.yml)
VVM_URL = "https://github.com/VOICEVOX/voicevox_vvm/releases/download/0.17.1/{vvm}"
# PRODUCT RULE (2026-12-26): no voice, style or preset may combine a minor / school-age character with a seductive
# style. "sultry" (and any native セクシー style) is offered ONLY on speakers that are officially adults on their
# official VOICEVOX profile (voicevox.hiroshiba.jp/dormitory/<id>/, read 2026-12-26). A speaker with no stated age, an
# age under 18, or a student (高校 / 高等部 / 学生) is NOT an adult here. Mirror: app/lib/audio/voice_policy.dart.
ADULT_ONLY = {"sultry"}
OFFICIAL_ADULT = {
    "青山龍星": "24 歳",
    "剣崎雌雄": "3600 歳",
    "雀松朱司": "26 歳",
    "冥鳴ひまり": "18 歳",
}
# Not adults under the rule (slot speakers): 四国めたん 17 歳 高等部二年生 · ずんだもん no age (ずんだ餅の精) ·
# 九州そら 0 歳 (外見年齢は17歳) · 東北きりたん 11歳 · 白上虎太郎 18 歳 but voiced as 声変わり直後の少年 ·
# 玄野武宏 20代前後 (not stated ≥ 18) · 中部つるぎ no age · 満別花丸 no age · ちび式じい no age (妖精) ·
# VOICEVOX Nemo 女声6 (no character profile).
_SP = json.load(open("/workspace/tools/voicevox/speakers.json")) if os.path.exists("/workspace/tools/voicevox/speakers.json") else []
STYLE_VVM = {}
for _c in _SP:
    if not _c["vvm"].startswith("s"):
        for _n, _i in _c["styles"]: STYLE_VVM.setdefault(_i, _c["vvm"])
_METAS = os.path.join(HERE, "..", "..", "app", "assets", "voice", "vvm_metas.json")
if not STYLE_VVM and os.path.exists(_METAS):  # same table, read from the app's copy of the models' metas.json
    for _v, _m in json.load(open(_METAS))["models"].items():
        for _c in _m["speakers"]:
            for _n, _i in _c["styles"]: STYLE_VVM.setdefault(_i, _v)


def allowed(speaker, emotion):
    """Rule above: a seductive emotion only for an officially adult speaker."""
    return emotion not in ADULT_ONLY or speaker in OFFICIAL_ADULT


# Intelligibility retune (CER matrix, voice_qa.py): cells whose clips measured > 5 % CER get their prosody push scaled
# down by this factor (0.5 = half way back to neutral prosody; the style itself is kept, so the emotion stays).
RETUNE = {
    ("f_adult", "excited"): 0.5,
    ("f_adult", "playful"): 0.25,
    ("f_adult", "sad"): 0.25,
    ("f_adult", "smug"): 0.25,
    ("f_adult", "tired"): 0.5,
    ("f_adult", "whisper"): 0.5,
    ("f_child", "happy"): 0.25,
    ("f_child", "nervous"): 0.25,
    ("f_child", "sad"): 0.25,
    ("f_child", "scared"): 0.25,
    ("f_child", "shy"): 0.25,
    ("f_child", "tipsy"): 0.5,
    ("f_child", "whisper"): 0.25,
    ("f_elder", "cold"): 0.25,
    ("f_elder", "scared"): 0.5,
    ("f_elder", "smug"): 0.5,
    ("f_elder", "whisper"): 0.25,
    ("f_elem", "sarcastic"): 0.5,
    ("f_elem", "surprised"): 0.25,
    ("f_elem", "tired"): 0.5,
    ("f_teen", "happy"): 0.25,
    ("f_teen", "playful"): 0.25,
    ("f_teen", "shy"): 0.25,
    ("f_teen", "tsundere"): 0.25,
    ("f_young", "angry"): 0.25,
    ("f_young", "cold"): 0.1,
    ("f_young", "playful"): 0.25,
    ("f_young", "sarcastic"): 0.25,
    ("f_young", "smug"): 0.5,
    ("f_young", "sultry"): 0.25,
    ("f_young", "tired"): 0.25,
    ("f_young", "tsundere"): 0.25,
    ("idol", "excited"): 0.5,
    ("idol", "happy"): 0.25,
    ("idol", "nervous"): 0.25,
    ("idol", "playful"): 0.25,
    ("idol", "sad"): 0.5,
    ("idol", "scared"): 0.5,
    ("idol", "smug"): 0.25,
    ("idol", "surprised"): 0.25,
    ("idol", "tipsy"): 0.5,
    ("idol", "tsundere"): 0.25,
    ("m_adult", "scared"): 0.5,
    ("m_adult", "smug"): 0.25,
    ("m_adult", "surprised"): 0.1,
    ("m_adult", "whisper"): 0.25,
    ("m_child", "excited"): 0.25,
    ("m_child", "happy"): 0.25,
    ("m_child", "nervous"): 0.5,
    ("m_child", "playful"): 0.25,
    ("m_child", "scared"): 0.5,
    ("m_child", "smug"): 0.25,
    ("m_child", "surprised"): 0.25,
    ("m_child", "tsundere"): 0.5,
    ("m_elder", "cold"): 0.5,
    ("m_elder", "excited"): 0.5,
    ("m_elder", "happy"): 0.25,
    ("m_elder", "nervous"): 0.25,
    ("m_elder", "neutral"): 0.25,
    ("m_elder", "playful"): 0.25,
    ("m_elder", "sad"): 0.25,
    ("m_elder", "sarcastic"): 0.25,
    ("m_elder", "scared"): 0.25,
    ("m_elder", "shy"): 0.25,
    ("m_elder", "sultry"): 0.25,
    ("m_elder", "surprised"): 0.25,
    ("m_elder", "tired"): 0.25,
    ("m_elder", "tsundere"): 0.25,
    ("m_elder", "whisper"): 0.1,
    ("m_elem", "angry"): 0.25,
    ("m_elem", "happy"): 0.25,
    ("m_elem", "nervous"): 0.5,
    ("m_elem", "sad"): 0.5,
    ("m_elem", "smug"): 0.5,
    ("m_teen", "excited"): 0.5,
    ("m_teen", "happy"): 0.25,
    ("m_teen", "nervous"): 0.5,
    ("m_teen", "tsundere"): 0.25,
    ("m_young", "nervous"): 0.5,
    ("m_young", "smug"): 0.25,
    ("m_young", "sultry"): 0.5,
    ("narrator", "sarcastic"): 0.5,
    ("narrator", "scared"): 0.5,
    ("narrator", "shy"): 0.5,
    ("narrator", "surprised"): 0.1,
}

# Crying / despair styles and the excited 喜び delivery lost words at their natural tempo (CER matrix): slow them a little.
SPEED_FIX = {("f_child", "sad"): 0.92, ("f_adult", "sad"): 0.92, ("m_teen", "happy"): 0.92, ("m_elem", "happy"): 0.94,
             # round 6: interjections (ねえ, へえ, え) were clipped short at the emotion tempo
             ("f_teen", "playful"): 0.92, ("m_child", "playful"): 0.92, ("f_young", "sarcastic"): 0.92, ("m_adult", "surprised"): 0.94,
             ("f_elder", "whisper"): 1.05}

# Round 7 (final): cells tuned by hand where no single prosody factor gave a clip both judges hear at ≤ 5 %.
# Final values (after the slot's age adjustment), still on the slot's own style and inside the limits below.
CELL_SET = {
    # ずんだもん happy: round 3–6 settings heard 合格 as 冒険/ゲスト (small 21–29 %); a little more lift and contour
    # at an unhurried tempo is heard right by both judges (0 %)
    ("f_child", "happy"): {"speed": 1.03, "pitch": 0.015, "intonation": 1.18},
    # 九州そら has no crying style: a slower, lower, lingering delivery (with the tremble DSP) reads as tearful and is
    # still heard word for word (0 % small); pitch −0.05 and speed 0.86 stay inside the limits
    ("f_young", "sad"): {"speed": 0.86, "pitch": -0.05, "intonation": 0.85, "pause": 1.7},
}

# Listening-proxy limits (natural voice, no chipmunk / slur): final pitch within ±0.12, speed within 0.85–1.20.
PITCH_LIM, SPEED_LIM = 0.12, (0.85, 1.20)
INTON_FLOOR = 0.70  # below this the contour goes flat and robotic (elderly slot flattening × sad/tired)


def resolve(slot, emotion):
    speaker, vvm, base, native, adj, _g, _d = SLOTS.get(slot) or SPECIAL[slot][:7]
    sp, pi, it, vo, pa = next(e[2] for e in EMOTIONS if e[0] == emotion)
    k = RETUNE.get((slot, emotion), 1.0)
    sp, pi, it, vo, pa = 1 + (sp - 1) * k, pi * k, 1 + (it - 1) * k, 1 + (vo - 1) * k, 1 + (pa - 1) * k
    if emotion in native:
        style = native[emotion]
        # the native style already carries the emotion (recorded by the voice actor): keep only a third of the
        # prosody push and half of the pause change, so it never sounds pushed or robotic
        sp, pi, it, vo, pa = 1 + (sp - 1) / 3, pi / 3, 1 + (it - 1) / 3, 1 + (vo - 1) / 3, 1 + (pa - 1) / 2
    else:
        style = base
        # QA (faster-whisper): a strong pitch-contour push on a voice without that native style became
        # unintelligible (ちび式じい angry at intonation 1.5: 73 % CER); cap it so emotion never costs the words.
        it = min(it, 1.35)
        sp = min(sp, 1.12)
    fsp = sp * adj[1] * SPEED_FIX.get((slot, emotion), 1.0)
    fpi = pi + adj[0]
    cs = CELL_SET.get((slot, emotion), {})
    fsp, fpi, it = cs.get("speed", fsp), cs.get("pitch", fpi), cs.get("intonation", it * adj[2]) / adj[2]
    vo, pa = cs.get("volume", vo), cs.get("pause", pa)
    fsp = min(max(fsp, SPEED_LIM[0]), SPEED_LIM[1])
    fpi = min(max(fpi, -PITCH_LIM), PITCH_LIM)
    return {"style": style, "vvm": STYLE_VVM.get(style, vvm), "speed": round(fsp, 3), "pitch": round(fpi, 3), "intonation": round(max(it * adj[2], INTON_FLOOR), 3),
            "volume": round(vo, 3), "pause": round(pa, 2), "native": emotion in native}


def main():
    slots = []
    for sid, (speaker, vvm, base, native, adj, gem, dsp) in SLOTS.items():
        g, a = sid.split("_")
        slots.append({"id": sid, "gender": g, "age": a, "speaker": speaker, "credit": credit(speaker), "vvm": vvm, "base_style": base,
                      "gemini_voice": gem, "dsp": dsp,
                      "official_adult": speaker in OFFICIAL_ADULT,
                      "emotions": {e[0]: resolve(sid, e[0]) for e in EMOTIONS if allowed(speaker, e[0])}})
    for sid, (speaker, vvm, base, native, adj, gem, dsp, fa) in SPECIAL.items():
        slots.append({"id": sid, "gender": "f" if sid == "idol" else "m", "age": "special", "label_fa": fa, "speaker": speaker, "credit": credit(speaker),
                      "vvm": vvm, "base_style": base, "gemini_voice": gem, "dsp": dsp, "official_adult": speaker in OFFICIAL_ADULT,
                      "emotions": {e[0]: resolve(sid, e[0]) for e in EMOTIONS if allowed(speaker, e[0])}})
    out = {
        "version": 2,
        "emotions": [{"id": e[0], "fa": e[1], "dsp": e[3], "preview": PREVIEW[e[0]][0]} for e in EMOTIONS],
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
    if not out["vvm_sizes_mb"]:
        out["vvm_sizes_mb"] = json.load(open(OUT)).get("vvm_sizes_mb", {}) if os.path.exists(OUT) else {}
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    json.dump(out, open(OUT, "w"), ensure_ascii=False, indent=1)
    print("wrote", OUT, len(slots), "slots", len(EMOTIONS), "emotions")


if __name__ == "__main__":
    main()
