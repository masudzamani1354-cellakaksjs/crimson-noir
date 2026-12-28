#!/usr/bin/env python3
"""Persian-headword dictionary for the Japanese-speaker side (look a Persian word up → Japanese meanings).

    python3 tools/dict_fa/build_fa_headwords.py --wikt-fa data/fa_dict/wikt_fa.jsonl.gz \
        --wikt-tr data/fa_dict/wikt_en_fa_ja.jsonl.gz --dict-fa dict_fa-r7.jsonl.gz --jm dictfa_entries.jsonl.gz \
        --out app/assets/content/fa_dict.json.gz

Licence-safe sources only, each meaning labelled with where it came from:
  wt — English Wiktionary translation tables (CC BY-SA 4.0, via kaikki.org / Wiktextract): a Persian word and a
       Japanese word listed in the SAME sense box of an English entry (e.g. "cat — domestic species": گربه / 猫 ねこ).
       The Japanese reading is the one Wiktionary gives with the word (never generated here).
  jm — the app's own dictionary reversed: a JMdict entry (EDRDG, CC BY-SA 4.0; word + reading from JMdict) whose
       Persian gloss — a machine translation of JMdict's English made for the app (tools/dict_fa, labelled
       「機械翻訳」 in the app) — is exactly this Persian word.
Headwords: Persian Wiktionary lemmas (with Wiktionary's vowelled spelling, romanization as Wiktionary writes it,
part of speech, English meanings) + every Persian word that has a Japanese meaning from wt or jm.
Persian is normalised for search like the app (tools/dict_fa/common.normalize_search: ي→ی, ك→ک, harakat/tatweel
dropped, ZWNJ → nothing). Output: compact JSON, gzipped (the app decodes and indexes it in a background isolate).
"""
import argparse
import gzip
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from common import normalize_search  # noqa: E402

PERSIAN = re.compile(r'[\u0600-\u06ff]')
KANA = re.compile(r'^[\u3040-\u30ff・ー]+$')
POS = {'noun', 'adj', 'verb', 'adv', 'intj', 'prep', 'pron', 'num', 'conj', 'phrase', 'postp', 'particle', 'det', 'proverb', 'prep_phrase'}


def jl(path):
    op = gzip.open if path.endswith('.gz') else open
    with op(path, 'rt', encoding='utf-8') as f:
        for line in f:
            line = line.strip()
            if line:
                yield json.loads(line)


def key(s):
    return normalize_search(s).replace('\u200c', '').replace(' ', '')


def split_gloss(s):
    s = re.sub(r'\([^)]*\)|（[^）]*）', '', s)
    return [x.strip(' .') for x in re.split(r'[،؛,;/]', s) if x.strip(' .')]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--wikt-fa', required=True)
    ap.add_argument('--wikt-tr', required=True)
    ap.add_argument('--dict-fa', required=True)
    ap.add_argument('--jm', required=True)
    ap.add_argument('--out', required=True)
    a = ap.parse_args()

    heads = {}  # key → entry

    def head(word):
        k = key(word)
        if not k:
            return None
        e = heads.get(k)
        if e is None:
            e = heads[k] = {'fa': normalize_search(word).replace(' ', ' '), 'v': '', 'r': '', 'pos': '', 'en': [], 'ja': []}
        return e

    # 1. Persian Wiktionary lemmas
    for d in jl(a.wikt_fa):
        e = head(d['w'])
        if e is None:
            continue
        if not e['v'] and d.get('v') and d['v'] != d['w']:
            e['v'] = d['v']
        if not e['r'] and d.get('r'):
            e['r'] = d['r']
        if not e['pos']:
            e['pos'] = d.get('pos', '')
        for g in d.get('en', []):
            if g not in e['en'] and len(e['en']) < 4:
                e['en'].append(g)

    # 2. Wiktionary translation tables (fa and ja in the same English sense box)
    n_wt = 0
    for d in jl(a.wikt_tr):
        jas = []
        for j in d['ja']:
            w = j.get('word', '')
            if not w or PERSIAN.search(w):
                continue
            kana = j.get('alt', '') if KANA.match(j.get('alt', '') or '') else ''  # Wiktionary's own kana; none for a kana word
            jas.append((w, kana))
        if not jas:
            continue
        sense = f"{d['en']} — {d['sense']}" if d.get('sense') else d['en']
        for f in d['fa']:
            w = f.get('word', '')
            if not PERSIAN.search(w) or len(w) > 40:
                continue
            e = head(w)
            if e is None:
                continue
            if not e['v'] and w != e['fa'] and key(w) == key(e['fa']):
                e['v'] = w  # Wiktionary's vowelled spelling
            # the romanization in translation tables is often Classical Persian (gurba for گربه): not used; the
            # reading shown is only the Persian entry's own (Iranian) one from step 1
            for jw, kana in jas[:4]:
                item = [jw, kana, 'wt', sense]
                if not any(x[0] == jw and x[2] == 'wt' for x in e['ja']):
                    e['ja'].append(item)
                    n_wt += 1

    # 3. The app's dictionary reversed (JMdict entry ← its Persian machine-translated gloss)
    jm = {d['id']: d for d in jl(a.jm)}
    n_jm = 0
    for d in jl(a.dict_fa):
        j = jm.get(d['id'])
        if j is None:
            continue
        seen = set()
        for line in d.get('fa', []):
            for item in split_gloss(line):
                if not PERSIAN.search(item) or len(item.split()) > 3 or item in seen:
                    continue
                seen.add(item)
                e = head(item)
                if e is None:
                    continue
                if any(x[2] == 'jm' and x[3] == d['id'] for x in e['ja']):
                    continue
                e['ja'].append([j['w'], j['r'] if j['r'] != j['w'] else '', 'jm', d['id'], j.get('rank') or 99])
                n_jm += 1
    # keep at most 8 JMdict words per headword, the most common first (JMdict priority rank, then JLPT)
    for e in heads.values():
        wt = [x for x in e['ja'] if x[2] == 'wt']
        jmx = sorted((x for x in e['ja'] if x[2] == 'jm'), key=lambda x: x[4])[:8]
        e['ja'] = wt + [x[:4] for x in jmx]

    out = []
    for k, e in sorted(heads.items(), key=lambda kv: kv[0]):
        if not e['ja'] and not e['en']:
            continue
        out.append([e['fa'], e['v'], e['r'], e['pos'], e['en'], e['ja']])
    meta = {
        'version': 1,
        'built': '2026-12-28',
        'sources': [
            {'code': 'wt', 'title': 'Wiktionary (English edition) translation tables and Persian entries — CC BY-SA 4.0, extracted by kaikki.org (Wiktextract), dump of 2026-10-30', 'url': 'https://kaikki.org/dictionary/Persian/'},
            {'code': 'jm', 'title': 'JMdict (EDRDG, CC BY-SA 4.0) with the app\'s machine-translated Persian glosses (tools/dict_fa)', 'url': 'https://www.edrdg.org/wiki/index.php/JMdict-EDICT_Dictionary_Project'},
        ],
        'counts': {'headwords': len(out), 'with_ja': sum(1 for x in out if x[5]), 'wt_pairs': n_wt, 'jm_pairs': n_jm},
        'e': out,
    }
    raw = json.dumps(meta, ensure_ascii=False, separators=(',', ':')).encode('utf-8')
    with gzip.GzipFile(a.out, 'wb', mtime=0, compresslevel=9) as f:
        f.write(raw)
    print(json.dumps(meta['counts']), len(raw), os.path.getsize(a.out))


if __name__ == '__main__':
    main()
