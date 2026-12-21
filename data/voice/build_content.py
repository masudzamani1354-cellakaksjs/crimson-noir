#!/usr/bin/env python3
"""Build Crimson Noir's bundled voice content (phrasebook, dialogues, grammar, kana sounds).

  python3 build_content.py readings-in  /tmp/rd/content_in.json
     → every sentence with its intended kana, for app/test/tool_readings_test.dart
  python3 build_content.py assets /tmp/rd/content_out.json
     → app/assets/content/{phrasebook,dialogues,grammar}.json (romaji = the engine's line with the verified reading)
       and data/voice/.jobs/*.json (VOICEVOX jobs for gen_audio.py)

A sentence whose kana the engine cannot reproduce (status "mismatch" without Latin letters, or "uncertain") is
reported in data/voice/READINGS_REPORT.md. Grammar points are only included when gen_grammar.py finished them;
the app lists the rest of the checklist as «به‌زودی».
"""
import glob, importlib.util, json, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
ASSETS = os.path.join(ROOT, "app", "assets", "content")
AUDIO = os.path.join(ROOT, "app", "assets", "audio")
JOBS = os.path.join(HERE, ".jobs")
LATIN = re.compile(r"[A-Za-z]")


def load(name):
    spec = importlib.util.spec_from_file_location(name, os.path.join(HERE, f"{name}.py"))
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m


def grammar_points():
    pts = []
    for f in sorted(glob.glob(os.path.join(ROOT, "data", "grammar", "points", "*.json"))):
        pts.append(json.load(open(f)))
    return pts


def sentences():
    pb = load("phrasebook_src")
    dl = load("dialogues_src")
    out = []
    for k, (fa, icon, ph) in pb.SCEN.items():
        for i, (f, ja, kana, en) in enumerate(ph):
            out.append({"id": f"pb.{k}.{i:02d}", "ja": ja, "kana": kana})
    for d in dl.D:
        for i, (slot, emo, fx, ja, kana, fa) in enumerate(d["lines"]):
            out.append({"id": f"dl.{d['id']}.{i:02d}", "ja": ja, "kana": kana})
    for p in grammar_points():
        for i, e in enumerate(p["examples"]):
            out.append({"id": f"gr.{p['id']}.ex{i}", "ja": e["ja"], "kana": e["kana"]})
        for r in ("polite", "casual", "rude"):
            out.append({"id": f"gr.{p['id']}.{r}", "ja": p["registers"][r]["ja"], "kana": p["registers"][r]["kana"]})
        out.append({"id": f"gr.{p['id']}.exercise", "ja": p["exercise"]["answer_ja"], "kana": p["exercise"]["answer_kana"]})
    return out


def main_in(path):
    s = sentences()
    json.dump(s, open(path, "w"), ensure_ascii=False)
    print(len(s), "sentences")


def main_assets(outp):
    res = {x["id"]: x for x in json.load(open(outp))}
    os.makedirs(ASSETS, exist_ok=True)
    os.makedirs(JOBS, exist_ok=True)
    report = []
    bad = set()

    def ek(id_):
        r = res.get(id_)
        return r["engine_kana"] if r and r["status"] in ("exact", "resolved", "mismatch") and not LATIN.search(r.get("romaji", "")) else None

    def info(id_, ja):
        r = res.get(id_)
        if r is None:
            return None
        ok = r["status"] in ("exact", "resolved") or (r["status"] == "mismatch" and LATIN.search(ja))
        if not ok:
            report.append(f"| {id_} | {ja} | {r['given_kana']} | {r['engine_kana']} | {r['status']} |")
            bad.add(id_)
        return {"romaji": r["romaji"], "tok": [[t[0], t[1], t[2]] for t in r["tokens"]], "rv": "ok" if ok else r["status"]}

    pb = load("phrasebook_src")
    phr = []
    jobs_pb = []
    for k, (fa, icon, ph) in pb.SCEN.items():
        items = []
        for i, (f, ja, kana, en) in enumerate(ph):
            id_ = f"pb.{k}.{i:02d}"
            items.append({"id": id_, "fa": f, "ja": ja, "kana": kana, "en": en, **info(id_, ja)})
            for slot in ("f_young", "m_adult"):
                jobs_pb.append({"id": f"{id_}.{slot}", "ja": ja, "kana": kana, "engine_kana": ek(id_), "slot": slot, "emotion": "neutral", "out": f"{AUDIO}/pb/{id_}.{slot}"})
        phr.append({"id": k, "fa": fa, "icon": icon, "items": items})
    json.dump({"version": 1, "scenarios": phr}, open(f"{ASSETS}/phrasebook.json", "w"), ensure_ascii=False)

    dl = load("dialogues_src")
    dls = []
    jobs_dl = []
    for d in dl.D:
        lines = []
        for i, (slot, emo, fx, ja, kana, fa) in enumerate(d["lines"]):
            id_ = f"dl.{d['id']}.{i:02d}"
            lines.append({"id": id_, "slot": slot, "emotion": emo, "effect": fx or None, "ja": ja, "kana": kana, "fa": fa, **info(id_, ja)})
            jobs_dl.append({"id": id_, "ja": ja, "kana": kana, "engine_kana": ek(id_), "slot": slot, "emotion": emo, "effect": fx or None, "out": f"{AUDIO}/dl/{id_}"})
        dls.append({**{k: v for k, v in d.items() if k != "lines"}, "lines": lines})
    json.dump({"version": 1, "dialogues": dls}, open(f"{ASSETS}/dialogues.json", "w"), ensure_ascii=False)

    check = json.load(open(os.path.join(ROOT, "data", "grammar", "checklist.json")))
    pts = {p["id"]: p for p in grammar_points()}
    rot = ["f_young", "m_adult", "f_teen", "m_teen"]
    jobs_gr = []
    gram = []
    for n, c in enumerate(check):
        p = pts.get(c["id"])
        if p and f"gr.{p['id']}.exercise" not in res:
            p = None  # generated after the last readings run: rerun readings-in + the tool first
        if not p:
            gram.append({"id": c["id"], "level": c["level"], "pattern": c["ja"], "meaning_en": c["meaning_en"], "ready": False})
            continue
        ex = []
        for i, e in enumerate(p["examples"]):
            id_ = f"gr.{p['id']}.ex{i}"
            ex.append({**e, "id": id_, **info(id_, e["ja"])})
            jobs_gr.append({"id": id_, "ja": e["ja"], "kana": e["kana"], "engine_kana": ek(id_), "slot": rot[(n + i) % 4], "emotion": "neutral", "out": f"{AUDIO}/gr/{id_}"})
        regs = {}
        for r in ("polite", "casual", "rude"):
            id_ = f"gr.{p['id']}.{r}"
            regs[r] = {**p["registers"][r], "id": id_, **info(id_, p["registers"][r]["ja"])}
        exr = {**p["exercise"], **info(f"gr.{p['id']}.exercise", p["exercise"]["answer_ja"])}
        gram.append({"id": p["id"], "level": p["level"], "ready": True, "pattern": p["pattern"], "meaning_fa": p["meaning_fa"],
                     "meaning_en": c["meaning_en"], "explanation_fa": p["explanation_fa"], "structure": p["structure"], "examples": ex,
                     "registers": regs, "exercise": exr, "quiz": p["quiz"], "notes_fa": p.get("notes_fa", [])})
    ready = sum(1 for g in gram if g["ready"])
    json.dump({"version": 1, "source": "JLPTsensei N5–N1 lists (checklist), content by gemini-3.1-flash-lite, romaji by the app engine",
               "ready": ready, "total": len(gram), "points": gram}, open(f"{ASSETS}/grammar.json", "w"), ensure_ascii=False)

    # kana sounds (one clip per hiragana; katakana shares the sound)
    kd = open(os.path.join(ROOT, "app", "lib", "features", "academy", "kana_data.dart")).read()
    kana = sorted(set(re.findall(r"'([\u3041-\u3096]{1,2})'", kd)))
    jobs_kana = [{"id": f"kana.{k}", "ja": k, "kana": k, "slot": "f_young", "emotion": "neutral", "speed": 0.85, "out": f"{AUDIO}/kana/k_" + "_".join("%04x" % ord(ch) for ch in k)} for k in kana]

    for name, j in (("phrasebook", jobs_pb), ("dialogues", jobs_dl), ("grammar", jobs_gr), ("kana", jobs_kana)):
        json.dump(j, open(f"{JOBS}/{name}.json", "w"), ensure_ascii=False)
        print(name, len(j), "jobs")
    with open(os.path.join(HERE, "READINGS_REPORT.md"), "w") as f:
        f.write("# Readings the engine could not confirm\n\nSentences whose intended kana the romaji engine cannot reproduce. "
                "The app shows the engine's romaji with uncertain words in crimson (never guessed); audio follows the verified kana.\n\n"
                f"{len(report)} of {len(res)} sentences.\n\n| id | ja | intended kana | engine | status |\n|---|---|---|---|---|\n")
        f.write("\n".join(report) + "\n")
    print(f"grammar ready {ready}/{len(gram)}; readings flagged: {len(report)}")


if __name__ == "__main__":
    {"readings-in": main_in, "assets": main_assets}[sys.argv[1]](sys.argv[2])
