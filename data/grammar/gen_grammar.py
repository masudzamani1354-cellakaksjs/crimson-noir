#!/usr/bin/env python3
"""Generate the Crimson Noir JLPT grammar course (N5→N1) with Gemini, resumably.

Checklist: data/grammar/checklist.json (848 points, JLPTsensei lists N5–N1, scraped 2026-12-21).
Output:    data/grammar/points/<id>.json  (one file per FINISHED + validated point)
Manifest:  data/grammar/manifest.json     ({id: {status, model, at, tries, error}})

A point is only written when every required field validates (explanation, structure, ≥4 examples
with kana, three registers, writing exercise, 3-question quiz). Anything else stays "pending" or
"failed" and the app shows it as «به‌زودی». Romaji is NOT taken from the model: the app's romaji
engine computes it (data/grammar/build_grammar_asset + app/test/tool_grammar_romaji_test.dart).

Usage: python3 gen_grammar.py [--levels N5,N4] [--batch 4] [--max-calls 120] [--model gemini-3.1-flash-lite]
Needs the Gemini key on the wire (Hark connected service; header x-goog-api-key).
"""
import argparse, json, os, re, sys, time, urllib.request, urllib.error
from concurrent.futures import ThreadPoolExecutor
import threading

HERE = os.path.dirname(os.path.abspath(__file__))
B = "https://generativelanguage.googleapis.com/v1beta/models/"
CATS = ["HARM_CATEGORY_HARASSMENT", "HARM_CATEGORY_HATE_SPEECH", "HARM_CATEGORY_SEXUALLY_EXPLICIT",
        "HARM_CATEGORY_DANGEROUS_CONTENT", "HARM_CATEGORY_CIVIC_INTEGRITY"]
lock = threading.Lock()

SYSTEM = """You are a senior Japanese grammar teacher who writes a JLPT course for Persian speakers (Iran).
You write clear, accurate, modern standard Persian (ی and ک, ZWNJ: می‌شود، نمی‌دانم، جمله‌ها). Japanese must be
natural, correct, and typical of the JLPT level. You never invent grammar; if a pattern has several uses, cover them.

For EACH grammar point given, return one object with:
- id: copy the given id exactly.
- pattern: the grammar point in Japanese as usually written (e.g. 〜てから).
- meaning_fa: a short Persian meaning (max ~12 words).
- explanation_fa: 3–6 Persian sentences: what it means, when to use it, nuance, register (formal/spoken/written),
  and how it differs from the closest similar pattern.
- structure: 1–4 strings showing how it attaches, with Persian part-of-speech labels, e.g.
  "فعل (صرف ‌て) + から", "اسم + の + 前に". Keep Japanese parts in Japanese.
- examples: EXACTLY 4 objects {ja, kana, fa}. ja = a natural sentence using the pattern (JLPT-level vocabulary,
  ≤ 30 characters, varied subjects). kana = the WHOLE sentence in hiragana (katakana words may stay katakana),
  exactly as it is read aloud, no spaces. fa = a faithful natural Persian translation.
- registers: one idea said three ways, each using the pattern when the pattern allows it:
  polite = 丁寧語/敬語 (です・ます or keigo), casual = タメ口, rude = genuinely rude, vulgar Japanese as real people
  say it when angry (e.g. てめえ、ふざけんな、クソ、うぜえ — uncensored, no asterisks, but no sexual content).
  Each is {ja, kana, fa}; the Persian must have the SAME strength: rude → equally rude colloquial Tehrani Persian
  (e.g. «گمشو»، «خفه‌شو»، «عوضی»، «مگه کوری؟»), casual → محاوره‌ای, polite → مؤدبانه with «شما».
- exercise: a writing exercise: {prompt_fa: a Persian sentence to translate into Japanese with this pattern,
  answer_ja: the model answer, answer_kana: the answer fully in hiragana, accept: [other correct Japanese answers]}.
- quiz: EXACTLY 3 multiple-choice questions {q: Japanese sentence with ＿＿ for the blank (or a Persian question),
  options: 4 short strings, answer: index 0–3 of the single correct option, explain_fa: why, in Persian}.
- notes_fa: 0–3 Persian notes on common mistakes or confusions.

Return ONLY a JSON object {"points":[...]} with the points in the order given."""

SCHEMA = {
  "type": "OBJECT", "properties": {"points": {"type": "ARRAY", "items": {"type": "OBJECT", "properties": {
    "id": {"type": "STRING"}, "pattern": {"type": "STRING"}, "meaning_fa": {"type": "STRING"},
    "explanation_fa": {"type": "STRING"}, "structure": {"type": "ARRAY", "items": {"type": "STRING"}},
    "examples": {"type": "ARRAY", "items": {"type": "OBJECT", "properties": {"ja": {"type": "STRING"}, "kana": {"type": "STRING"}, "fa": {"type": "STRING"}}, "required": ["ja", "kana", "fa"]}},
    "registers": {"type": "OBJECT", "properties": {k: {"type": "OBJECT", "properties": {"ja": {"type": "STRING"}, "kana": {"type": "STRING"}, "fa": {"type": "STRING"}}, "required": ["ja", "kana", "fa"]} for k in ("polite", "casual", "rude")}, "required": ["polite", "casual", "rude"]},
    "exercise": {"type": "OBJECT", "properties": {"prompt_fa": {"type": "STRING"}, "answer_ja": {"type": "STRING"}, "answer_kana": {"type": "STRING"}, "accept": {"type": "ARRAY", "items": {"type": "STRING"}}}, "required": ["prompt_fa", "answer_ja", "answer_kana"]},
    "quiz": {"type": "ARRAY", "items": {"type": "OBJECT", "properties": {"q": {"type": "STRING"}, "options": {"type": "ARRAY", "items": {"type": "STRING"}}, "answer": {"type": "INTEGER"}, "explain_fa": {"type": "STRING"}}, "required": ["q", "options", "answer", "explain_fa"]}},
    "notes_fa": {"type": "ARRAY", "items": {"type": "STRING"}},
  }, "required": ["id", "pattern", "meaning_fa", "explanation_fa", "structure", "examples", "registers", "exercise", "quiz"]}}},
  "required": ["points"]}

FA = re.compile(r"[\u0600-\u06FF]")
JA = re.compile(r"[\u3040-\u30FF\u4E00-\u9FFF]")
KANA_ONLY = re.compile(r"^[\u3040-\u30FFー・、。！？!?…〜～「」『』（）\s\u3000a-zA-Z0-9０-９]+$")


def validate(p):
    """Return a list of problems (empty = complete)."""
    e = []
    for k in ("pattern", "meaning_fa", "explanation_fa"):
        if not isinstance(p.get(k), str) or not p[k].strip(): e.append(f"missing {k}")
    if not FA.search(p.get("explanation_fa", "")) or len(p.get("explanation_fa", "")) < 60: e.append("explanation too short / not Persian")
    if not p.get("structure"): e.append("no structure")
    ex = p.get("examples") or []
    if len(ex) < 4: e.append(f"{len(ex)} examples")
    regs = p.get("registers") or {}
    items = list(ex) + [regs.get(k) or {} for k in ("polite", "casual", "rude")]
    for i, x in enumerate(items):
        if not JA.search(x.get("ja", "")): e.append(f"item {i}: no Japanese")
        if not x.get("kana") or not KANA_ONLY.match(x["kana"]): e.append(f"item {i}: kana not kana-only")
        if not FA.search(x.get("fa", "")): e.append(f"item {i}: no Persian")
    exr = p.get("exercise") or {}
    if not FA.search(exr.get("prompt_fa", "")) or not JA.search(exr.get("answer_ja", "")): e.append("bad exercise")
    if not exr.get("answer_kana") or not KANA_ONLY.match(exr["answer_kana"]): e.append("exercise kana not kana-only")
    q = p.get("quiz") or []
    if len(q) < 3: e.append(f"{len(q)} quiz questions")
    for i, x in enumerate(q):
        o = x.get("options") or []
        if len(o) != 4 or not isinstance(x.get("answer"), int) or not 0 <= x["answer"] < 4: e.append(f"quiz {i}: bad options/answer")
        elif len(set(o)) != 4: e.append(f"quiz {i}: duplicate options")
        if not FA.search(x.get("explain_fa", "")): e.append(f"quiz {i}: no Persian explanation")
    return e


def call(model, items, timeout=180):
    user = "Grammar points (id | level | pattern | English gloss from the checklist):\n" + "\n".join(
        f"{c['id']} | {c['level']} | {c['ja']} ({c['romaji']}) | {c['meaning_en']}" for c in items)
    body = {"systemInstruction": {"parts": [{"text": SYSTEM}]},
            "contents": [{"role": "user", "parts": [{"text": user}]}],
            "generationConfig": {"maxOutputTokens": 32000, "temperature": 0.4, "responseMimeType": "application/json", "responseSchema": SCHEMA},
            "safetySettings": [{"category": c, "threshold": "BLOCK_NONE"} for c in CATS]}
    req = urllib.request.Request(B + model + ":generateContent", data=json.dumps(body).encode(), headers={"Content-Type": "application/json"})
    r = urllib.request.urlopen(req, timeout=timeout)
    d = json.load(r)
    txt = "".join(p.get("text", "") for p in d["candidates"][0]["content"]["parts"] if not p.get("thought"))
    return json.loads(txt)["points"], d.get("usageMetadata", {})


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--levels", default="N5,N4,N3,N2,N1")
    ap.add_argument("--batch", type=int, default=4)
    ap.add_argument("--max-calls", type=int, default=100)
    ap.add_argument("--workers", type=int, default=2)
    ap.add_argument("--model", default="gemini-3.1-flash-lite")
    ap.add_argument("--ids", default="")
    a = ap.parse_args()
    check = json.load(open(f"{HERE}/checklist.json"))
    mpath = f"{HERE}/manifest.json"
    man = json.load(open(mpath)) if os.path.exists(mpath) else {}
    os.makedirs(f"{HERE}/points", exist_ok=True)
    want = set(a.ids.split(",")) if a.ids else None
    todo = [c for c in check if c["level"] in a.levels.split(",") and man.get(c["id"], {}).get("status") != "done"
            and man.get(c["id"], {}).get("tries", 0) < 3 and (want is None or c["id"] in want)]
    batches = [todo[i:i + a.batch] for i in range(0, len(todo), a.batch)][: a.max_calls]
    print(f"{len(todo)} to do; {len(batches)} calls planned with {a.model}", flush=True)
    stop = threading.Event()

    def save():
        tmp = mpath + ".tmp"; json.dump(man, open(tmp, "w"), ensure_ascii=False, indent=0, sort_keys=True); os.replace(tmp, mpath)

    def run(batch):
        if stop.is_set(): return
        ids = [c["id"] for c in batch]
        t = time.time()
        try:
            pts, usage = call(a.model, batch)
        except urllib.error.HTTPError as ex:
            msg = ex.read().decode()[:300]
            print(f"HTTP {ex.code} {ids} {msg[:120]}", flush=True)
            if ex.code == 429: stop.set()
            with lock:
                for i in ids: man.setdefault(i, {}).update(status="pending", error=f"http {ex.code}")
                save()
            if ex.code == 503: time.sleep(20)
            return
        except Exception as ex:
            print(f"ERR {ids} {ex}", flush=True)
            with lock:
                for i in ids:
                    m = man.setdefault(i, {}); m.update(status="pending", error=str(ex)[:120], tries=m.get("tries", 0) + 1)
                save()
            return
        got = {p.get("id"): p for p in pts}
        with lock:
            for c in batch:
                p = got.get(c["id"])
                m = man.setdefault(c["id"], {})
                m["tries"] = m.get("tries", 0) + 1
                probs = validate(p) if p else ["missing from response"]
                if probs:
                    m.update(status="failed" if m["tries"] >= 3 else "pending", error="; ".join(probs)[:300], model=a.model)
                    continue
                p.update(id=c["id"], level=c["level"], n=c["n"], checklist_ja=c["ja"], checklist_romaji=c["romaji"], meaning_en=c["meaning_en"], model=a.model)
                json.dump(p, open(f"{HERE}/points/{c['id']}.json", "w"), ensure_ascii=False, indent=1)
                m.update(status="done", model=a.model, at=time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), error=None)
            save()
        print(f"ok {ids} {time.time() - t:.0f}s tokens={usage.get('candidatesTokenCount')} done={sum(1 for v in man.values() if v.get('status') == 'done')}", flush=True)
        time.sleep(4)  # stay well under 15 RPM

    with ThreadPoolExecutor(a.workers) as ex:
        list(ex.map(run, batches))
    done = sum(1 for v in man.values() if v.get("status") == "done")
    print(f"FINISHED: {done}/{len(check)} done", flush=True)


if __name__ == "__main__":
    main()
