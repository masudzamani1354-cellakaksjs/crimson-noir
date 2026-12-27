#!/usr/bin/env python3
"""Verbs and adjectives of the JLPT vocabulary lists (Jonathan Waller, matched to JMdict by stephenmk/yomitan-jlpt-vocab)
with their JMdict part of speech -> app/assets/content/conj_words.json (conjugation engine word list).

Usage: build_words.py <data_cache_dir> <out.json>
Sources: JMdict_e_examp.gz (EDRDG, CC BY-SA 4.0), n1..n5.csv (CC BY-SA 4.0 / CC BY).
Nothing is guessed: class comes from JMdict's POS tag; words whose POS is not one we conjugate are skipped.
"""
import csv, gzip, json, re, sys
from xml.etree import ElementTree as ET

CLS = {
    'v1': 'ichidan', 'v1-s': 'ichidan_kureru', 'v5aru': 'godan_aru', 'v5k-s': 'godan_iku', 'v5r-i': 'godan_aru_neg',
    'v5u-s': 'godan_u_s', 'vk': 'kuru', 'vs-i': 'suru', 'vs-s': 'suru_s', 'vz': 'zuru',
    'adj-i': 'adj_i', 'adj-ix': 'adj_ii', 'adj-na': 'adj_na',
}
for e in 'bgkmnrstu':
    CLS[f'v5{e}'] = 'godan'

def main(cache, out):
    level = {}
    for n in range(5, 0, -1):
        with open(f'{cache}/n{n}.csv', encoding='utf-8') as f:
            for row in csv.DictReader(f):
                if not row['jmdict_seq'].strip():
                    continue
                level.setdefault(int(row['jmdict_seq']), (n, row['kana'], row['kanji']))
    raw = gzip.open(f'{cache}/JMdict_e_examp.gz').read().decode('utf-8')
    raw = re.sub(r'&([a-z0-9-]+);', r'\1', raw)  # keep entity names as plain text
    root = ET.fromstring(raw)
    words = []
    for ent in root.iter('entry'):
        seq = int(ent.findtext('ent_seq'))
        if seq not in level:
            continue
        n, kana, kanji = level[seq]
        pos = []
        gl = None
        for s in ent.iter('sense'):
            pos += [p.text for p in s.findall('pos')]
            if gl is None:
                g = s.find('gloss')
                gl = g.text if g is not None else None
        cls = None
        for p in pos:
            if p in CLS:
                cls = CLS[p]
                break
        surf = kanji or kana
        if cls is None and 'vs' in pos and not surf.endswith('する'):
            # a noun that takes the verb する (JMdict POS 'vs'): listed as noun+する
            cls, surf, kana, kanji = 'suru', surf + 'する', kana + 'する', (kanji + 'する' if kanji else '')
            words.append({'w': surf, 'r': kana, 'c': cls, 'n': n, 'seq': seq, 'en': gl, 'vs': 1})
            continue
        if cls is None:
            continue
        # the list's spelling must be a real JMdict spelling of this entry
        kebs = [k.text for k in ent.iter('keb')]
        rebs = [r.text for r in ent.iter('reb')]
        if kanji and kanji not in kebs or kana not in rebs:
            continue
        if cls.startswith('suru') and not surf.endswith('する'):
            continue
        words.append({'w': surf, 'r': kana, 'c': cls, 'n': n, 'seq': seq, 'en': gl})
    if not any(w['w'] == 'する' for w in words):
        # する itself (JMdict 1157170, vs-i, JLPT N5): the lists give it without a kanji spelling
        words.append({'w': 'する', 'r': 'する', 'c': 'suru', 'n': 5, 'seq': 1157170, 'en': 'to do'})
    words.sort(key=lambda x: (-x['n'], x['r']))
    json.dump({'version': 1, 'source': 'JMdict (EDRDG, CC BY-SA 4.0) POS + JLPT lists by Jonathan Waller via stephenmk/yomitan-jlpt-vocab',
               'words': words}, open(out, 'w', encoding='utf-8'), ensure_ascii=False, separators=(',', ':'))
    from collections import Counter
    print(len(words), Counter(w['c'] for w in words))

main(*sys.argv[1:])
