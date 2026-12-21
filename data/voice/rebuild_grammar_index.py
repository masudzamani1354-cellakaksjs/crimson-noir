#!/usr/bin/env python3
"""Rebuild app/assets/audio/index_grammar.json from the gr/*.ogg clips that are present (when the index was lost).

Mora timings are recomputed with the same VOICEVOX AudioQuery and reading choice as gen_audio.synth (no synthesis),
the length comes from the Ogg file itself. Only ids that exist in app/assets/content/grammar.json are indexed, and only
when the job's kana still matches the content (a clip whose sentence changed is never indexed).
Usage: python3 rebuild_grammar_index.py [--limit N]   (resumable: keeps entries already in the index)
"""
import glob, json, os, struct, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
AUDIO = os.path.join(ROOT, "app", "assets", "audio")
IDX = os.path.join(AUDIO, "index_grammar.json")


def ogg_ms(path):
    b = open(path, "rb").read()
    pre = struct.unpack_from("<H", b, b.find(b"OpusHead") + 10)[0]
    i = b.rfind(b"OggS")
    gran = struct.unpack_from("<q", b, i + 6)[0]
    return round((gran - pre) / 48)


def main():
    limit = int(sys.argv[sys.argv.index("--limit") + 1]) if "--limit" in sys.argv else 10 ** 9
    content = json.load(open(os.path.join(ROOT, "app", "assets", "content", "grammar.json")))
    want = {e["id"]: e for p in content["points"] if p.get("ready") for e in p["examples"]}
    jobs = {j["id"]: j for j in json.load(open(os.path.join(HERE, ".jobs", "grammar.json")))}
    index = json.load(open(IDX)) if os.path.exists(IDX) else {}
    present = {os.path.basename(f)[:-4]: f for f in glob.glob(os.path.join(AUDIO, "gr", "*.ogg"))}
    index = {k: v for k, v in index.items() if k in present and k in want}
    todo = [k for k in sorted(present) if k in want and k not in index]
    import gen_audio as g, vv  # noqa: E402
    s = vv.syn()
    n = 0
    for id_ in todo[:limit]:
        j = jobs.get(id_)
        if not j or j["ja"] != want[id_]["ja"] or j["kana"] != want[id_]["kana"]:
            print("SKIP (job/content mismatch)", id_)
            continue
        e = g.SLOTS[j["slot"]]["emotions"].get(j["emotion"]) or g.SLOTS[j["slot"]]["emotions"]["neutral"]
        st = e["style"]
        vv.ensure(st)
        q = s.create_audio_query(j["ja"], st)
        used = "ja"
        oj = g.query_vowels(q)
        given = g.vowels(j["kana"]) if j.get("kana") else None
        eng = g.vowels(j["engine_kana"]) if j.get("engine_kana") else None
        if given and given != oj:
            if eng and eng == oj:
                used = "ja"
            elif eng is None or eng == given:
                kq = s.create_audio_query(j["kana"], st)
                if g.vowels(j["kana"]) == g.query_vowels(kq):
                    q, used = kq, "kana"
                else:
                    used = "ja?"
            else:
                used = "ja?"
        q.speed_scale = e["speed"] * j.get("speed", 1.0)
        q.pre_phoneme_length = 0.05
        index[id_] = {"file": f"gr/{id_}.ogg", "moras": g.timings(q), "ms": ogg_ms(present[id_]), "read": used,
                      "slot": j["slot"], "emotion": j["emotion"], "effect": j.get("effect") or None}
        n += 1
        if n % 200 == 0:
            json.dump(index, open(IDX, "w"), ensure_ascii=False)
    json.dump(dict(sorted(index.items())), open(IDX, "w"), ensure_ascii=False)
    print(f"{n} new; index has {len(index)}; remaining {max(0, len(todo) - limit)}")


if __name__ == "__main__":
    main()
