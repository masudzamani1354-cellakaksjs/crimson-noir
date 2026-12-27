#!/usr/bin/env python3
"""Build app/assets/db/dict.sqlite from EDRDG JMdict (with examples), KANJIDIC2, KanjiVG and JLPT lists.

Usage: build_dict.py --cache DIR --out PATH

Inputs (downloaded by build_assets.sh into --cache):
  JMdict_e_examp.gz   EDRDG JMdict, English-only, with Tatoeba example sentences (CC BY-SA 4.0)
  kanjidic2.xml.gz    EDRDG KANJIDIC2 (CC BY-SA 4.0)
  kanjivg-main.zip    KanjiVG release (CC BY-SA 3.0)
  n1.csv..n5.csv      JLPT vocabulary lists by Jonathan Waller (tanos.co.uk), matched to JMdict
                      sequence numbers by stephenmk/yomitan-jlpt-vocab (CC BY-SA 4.0)
  kanji.json          davidluzgouveia/kanji-data (MIT): new-JLPT (N5..N1) levels for kanji,
                      also derived from Jonathan Waller's lists
  JmdictFurigana.json.tar.gz  Doublevil/JmdictFurigana (CC BY-SA 4.0): reading aligned kanji by
                      kanji; gives the morpheme boundaries for the romaji column (小売 = kouri)

Everything in the database comes from these sources; nothing is generated or guessed except the
romaji column, which is a deterministic kana->Hepburn conversion (data/hepburn.py) that does not
join vowels across a morpheme boundary (data/furigana.py).
"""
from __future__ import annotations

import argparse
import csv
import gzip
import io
import json
import os
import re
import sqlite3
import sys
import time
import unicodedata
import xml.etree.ElementTree as ET
import zipfile
import zlib
from collections import defaultdict

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from hepburn import fold_romaji, is_kana, reading_to_hepburn  # noqa: E402
from furigana import boundary_readings  # noqa: E402

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'tools', 'dict_fa'))
from common import normalize_search, read_jsonl as read_fa_jsonl, senses_hash, validate as validate_fa  # noqa: E402

COMMON_PRI = {'news1', 'ichi1', 'spec1', 'spec2', 'gai1'}
SCHEMA_VERSION = 1

SCHEMA = """
PRAGMA page_size = 4096;
CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT) WITHOUT ROWID;
CREATE TABLE tag(code TEXT PRIMARY KEY, description TEXT) WITHOUT ROWID;
-- one row per JMdict entry; the headword is form(kind 0, ord 0) else form(kind 1, ord 0)
CREATE TABLE entry(
  id INTEGER PRIMARY KEY,          -- JMdict ent_seq
  common INTEGER NOT NULL,         -- 1 = JMdict "common" (news1/ichi1/spec1/spec2/gai1)
  rank INTEGER NOT NULL,           -- nf01..nf48 -> 1..48, other common 49, rest 99 (lower = more frequent)
  jlpt INTEGER                     -- 5..1 (N5..N1) or NULL
);
-- every written form; kind 0 = kanji, 1 = kana reading
CREATE TABLE form(
  entry_id INTEGER NOT NULL,
  kind INTEGER NOT NULL,
  ord INTEGER NOT NULL,
  text TEXT NOT NULL,
  info TEXT,                       -- ke_inf / re_inf codes, comma separated (e.g. ateji, ok, sk)
  pri TEXT,                        -- priority codes, comma separated
  restr TEXT,                      -- re_restr: kanji forms this reading applies to ('|' sep)
  romaji TEXT,                     -- kana forms only
  PRIMARY KEY(entry_id, kind, ord)
) WITHOUT ROWID;
CREATE INDEX form_text ON form(text);
CREATE TABLE sense(
  entry_id INTEGER NOT NULL,
  ord INTEGER NOT NULL,
  pos TEXT,                        -- JMdict POS codes, comma separated (see tag table)
  misc TEXT,                       -- usage codes: hon, hum, pol, col, sl, vulg, derog, arch, ...
  field TEXT,
  dial TEXT,
  info TEXT,
  gloss TEXT NOT NULL,             -- English glosses joined by '; '
  xref TEXT,                       -- cross references (see also / synonyms), '|' separated
  ant TEXT,                        -- antonyms, '|' separated
  stagk TEXT,
  stagr TEXT,
  lsource TEXT,                    -- loanword source language:word
  gloss_fa TEXT,                   -- Persian line for this sense (machine translation of the English, tools/dict_fa) or NULL
  PRIMARY KEY(entry_id, ord)
) WITHOUT ROWID;
-- Tatoeba example sentences attached by JMdict to a sense
CREATE TABLE example(
  entry_id INTEGER NOT NULL,
  sense_ord INTEGER NOT NULL,
  ex_text TEXT,                    -- the form of the word as used in the sentence
  ja TEXT NOT NULL,
  en TEXT,
  source TEXT                      -- 'tat:<tatoeba id>'
);
CREATE INDEX example_entry ON example(entry_id);
-- Full text search, rowid = entry id. Contentless (the text lives in the tables above) and without
-- column sizes to keep the file small, so results are ranked by entry.common/entry.rank, not bm25.
-- Kanji/kana search uses the form_text B-tree (exact + prefix) and a substring scan as a fallback;
-- a trigram FTS index for it was measured at +15 MB and dropped.
CREATE VIRTUAL TABLE gloss_fts USING fts5(gloss, content='', columnsize=0, tokenize='unicode61 remove_diacritics 2');
CREATE VIRTUAL TABLE romaji_fts USING fts5(romaji, content='', columnsize=0, detail=none, tokenize='unicode61 remove_diacritics 2');
-- Persian glosses of the common words (sense.gloss_fa) come from the pinned release asset in data/dict_fa.lock.json
-- (machine translation, tools/dict_fa). fa_gloss holds every Persian line of an entry, normalised like the app's
-- normalizePersian (ZWNJ -> space, Arabic yeh/kaf -> Persian, no harakat/tatweel), for Persian search.
CREATE TABLE fa_gloss(entry_id INTEGER PRIMARY KEY, norm TEXT NOT NULL);
-- AI Persian meanings fetched on demand for the other words are cached in the app's user database.
-- Kanji Persian meanings (meanings_fa) come from the committed data/kanji_fa.json (data/gen_kanji_fa.py).
CREATE TABLE kanji(
  literal TEXT PRIMARY KEY,
  meanings TEXT,                   -- English meanings '; '
  onyomi TEXT,                     -- katakana, '、' separated
  kunyomi TEXT,                    -- hiragana with okurigana dot, '、' separated
  nanori TEXT,
  strokes INTEGER,
  grade INTEGER,
  freq INTEGER,                    -- KANJIDIC2 newspaper frequency rank (1 = most frequent)
  jlpt INTEGER,                    -- new JLPT level 5..1 or NULL
  radical INTEGER,                 -- classical radical number
  components TEXT,                 -- JSON list of top level KanjiVG components [{"e":"子","p":"bottom"}]
  meanings_fa TEXT                 -- Persian meanings '؛ ' (AI translation of KANJIDIC2 English) or NULL
) WITHOUT ROWID;
CREATE INDEX kanji_jlpt ON kanji(jlpt, freq);
CREATE TABLE kanji_word(kanji TEXT NOT NULL, ord INTEGER NOT NULL, entry_id INTEGER NOT NULL,
  PRIMARY KEY(kanji, ord)) WITHOUT ROWID;
-- KanjiVG stroke data, zlib-compressed JSON {"d": [svg path per stroke, in order], "n": [[x, y] label
-- position per stroke]} in KanjiVG's 109x109 coordinate space.
CREATE TABLE stroke(ch TEXT PRIMARY KEY, data BLOB NOT NULL) WITHOUT ROWID;
"""

ENTITY_DECL = re.compile(r'<!ENTITY\s+([\w.-]+)\s+"([^"]*)">')
ENTITY_REF = re.compile(r'&([\w.-]+);')
XML_ENTITIES = {'amp', 'lt', 'gt', 'quot', 'apos'}


def log(*a):
    print('[build_dict]', *a, flush=True)


def read_xml_with_codes(path: str):
    """Return (entity_descriptions, xml_bytes_without_doctype) with &code; replaced by code."""
    with gzip.open(path, 'rt', encoding='utf-8') as f:
        text = f.read()
    ents = dict(ENTITY_DECL.findall(text[: text.find(']>') + 2])) if ']>' in text[:2_000_000] else {}
    start = text.find(']>')
    if start != -1 and start < 2_000_000:
        text = text[start + 2:]

    def sub(m):
        name = m.group(1)
        return m.group(0) if name in XML_ENTITIES else name

    text = ENTITY_REF.sub(sub, text)
    return ents, text.encode('utf-8')


def parse_jmdict(path: str):
    ents, data = read_xml_with_codes(path)
    entries = []
    for _, el in ET.iterparse(io.BytesIO(data), events=('end',)):
        if el.tag != 'entry':
            continue
        seq = int(el.findtext('ent_seq'))
        kanji = []
        for k in el.findall('k_ele'):
            kanji.append({
                'text': k.findtext('keb'),
                'info': [x.text for x in k.findall('ke_inf')],
                'pri': [x.text for x in k.findall('ke_pri')],
            })
        kana = []
        for r in el.findall('r_ele'):
            kana.append({
                'text': r.findtext('reb'),
                'info': [x.text for x in r.findall('re_inf')],
                'pri': [x.text for x in r.findall('re_pri')],
                'restr': [x.text for x in r.findall('re_restr')],
                'nokanji': r.find('re_nokanji') is not None,
            })
        senses = []
        last_pos: list[str] = []
        for s in el.findall('sense'):
            pos = [x.text for x in s.findall('pos')]
            if pos:
                last_pos = pos
            else:
                pos = last_pos  # JMdict: POS carries over to following senses
            examples = []
            for ex in s.findall('example'):
                ja = en = None
                for sent in ex.findall('ex_sent'):
                    lang = sent.get('{http://www.w3.org/XML/1998/namespace}lang')
                    if lang == 'jpn':
                        ja = sent.text
                    elif lang == 'eng':
                        en = sent.text
                src = ex.find('ex_srce')
                if ja:
                    examples.append({
                        'text': ex.findtext('ex_text'), 'ja': ja, 'en': en,
                        'src': f"{src.get('exsrc_type')}:{src.text}" if src is not None else None,
                    })
            lsource = []
            for ls in s.findall('lsource'):
                lang = ls.get('{http://www.w3.org/XML/1998/namespace}lang', 'eng')
                lsource.append(f"{lang}:{ls.text or ''}")
            senses.append({
                'pos': pos,
                'misc': [x.text for x in s.findall('misc')],
                'field': [x.text for x in s.findall('field')],
                'dial': [x.text for x in s.findall('dial')],
                'info': '; '.join(x.text for x in s.findall('s_inf') if x.text),
                'gloss': [x.text for x in s.findall('gloss') if x.text],
                'xref': [x.text for x in s.findall('xref') if x.text],
                'ant': [x.text for x in s.findall('ant') if x.text],
                'stagk': [x.text for x in s.findall('stagk')],
                'stagr': [x.text for x in s.findall('stagr')],
                'lsource': lsource,
                'examples': examples,
            })
        entries.append({'seq': seq, 'kanji': kanji, 'kana': kana, 'senses': senses})
        el.clear()
    return ents, entries


def rank_of(pris: list[str]) -> tuple[int, int]:
    common = 1 if any(p in COMMON_PRI for p in pris) else 0
    rank = 99
    for p in pris:
        if p.startswith('nf'):
            try:
                rank = min(rank, int(p[2:]))
            except ValueError:
                pass
    if common and rank == 99:
        rank = 49
    return common, rank


def load_jlpt_vocab(cache: str) -> dict[int, int]:
    levels: dict[int, int] = {}
    for n in (1, 2, 3, 4, 5):  # easier level wins
        p = os.path.join(cache, f'n{n}.csv')
        if not os.path.exists(p):
            log('WARNING missing', p)
            continue
        with open(p, encoding='utf-8') as f:
            for row in csv.DictReader(f):
                try:
                    seq = int(row['jmdict_seq'])
                except (KeyError, ValueError):
                    continue
                levels[seq] = max(levels.get(seq, 0), n)
    return levels


def parse_kanjidic(path: str):
    with gzip.open(path, 'rb') as f:
        data = f.read()
    # kanjidic2 has a DOCTYPE with no custom entities; strip it to keep expat happy
    start = data.find(b']>')
    if start != -1 and start < 200_000:
        data = data[start + 2:]
    out = {}
    header = {}
    for _, el in ET.iterparse(io.BytesIO(data), events=('end',)):
        if el.tag == 'header':
            header = {c.tag: c.text for c in el}
        if el.tag != 'character':
            continue
        lit = el.findtext('literal')
        misc = el.find('misc')
        rm = el.find('reading_meaning')
        on, kun, meanings, nanori = [], [], [], []
        if rm is not None:
            for g in rm.findall('rmgroup'):
                for r in g.findall('reading'):
                    t = r.get('r_type')
                    if t == 'ja_on':
                        on.append(r.text)
                    elif t == 'ja_kun':
                        kun.append(r.text)
                for m in g.findall('meaning'):
                    if m.get('m_lang') in (None, 'en'):
                        meanings.append(m.text)
            nanori = [x.text for x in rm.findall('nanori')]
        rad = None
        for rv in el.findall('radical/rad_value'):
            if rv.get('rad_type') == 'classical':
                rad = int(rv.text)
        sc = misc.findall('stroke_count') if misc is not None else []
        out[lit] = {
            'meanings': meanings, 'on': on, 'kun': kun, 'nanori': nanori,
            'strokes': int(sc[0].text) if sc else None,
            'grade': int(misc.findtext('grade')) if misc is not None and misc.findtext('grade') else None,
            'freq': int(misc.findtext('freq')) if misc is not None and misc.findtext('freq') else None,
            'radical': rad,
        }
        el.clear()
    return header, out


KVG = '{http://kanjivg.tagaini.net}'
NUM_RE = re.compile(r'matrix\(1 0 0 1 ([\d.]+) ([\d.]+)\)')


def parse_kanjivg(zip_path: str):
    strokes = {}
    comps = {}
    with zipfile.ZipFile(zip_path) as z:
        for name in z.namelist():
            m = re.match(r'(?:.*/)?kanji/([0-9a-f]{5})\.svg$', name)
            if not m:
                continue
            ch = chr(int(m.group(1), 16))
            raw = z.read(name).decode('utf-8')
            # the kvg namespace uri differs between releases; normalise it
            raw = re.sub(r'xmlns:kvg="[^"]*"', 'xmlns:kvg="http://kanjivg.tagaini.net"', raw)
            raw = re.sub(r'<!DOCTYPE[^\[]*\[.*?\]>', '', raw, flags=re.S)
            try:
                root = ET.fromstring(raw)
            except ET.ParseError as e:
                log('skip', name, e)
                continue
            paths = []
            for p in root.iter('{http://www.w3.org/2000/svg}path'):
                pid = p.get('id', '')
                sm = re.search(r'-s(\d+)$', pid)
                if sm:
                    paths.append((int(sm.group(1)), p.get('d')))
            paths.sort()
            nums = []
            for t in root.iter('{http://www.w3.org/2000/svg}text'):
                nm = NUM_RE.search(t.get('transform', ''))
                if nm and t.text and t.text.strip().isdigit():
                    nums.append((int(t.text.strip()), [float(nm.group(1)), float(nm.group(2))]))
            nums.sort()
            if not paths:
                continue
            strokes[ch] = ([d for _, d in paths], [xy for _, xy in nums])
            # components: element groups directly under the character's root group
            top = None
            for g in root.iter('{http://www.w3.org/2000/svg}g'):
                if g.get(f'{KVG}element') == ch or (g.get('id', '').endswith(m.group(1)) and g.get('id', '').startswith('kvg:0')):
                    top = g
                    break
            lst = []

            def walk(node, inherited_pos=None):
                for g in node.findall('{http://www.w3.org/2000/svg}g'):
                    e = g.get(f'{KVG}element')
                    pos = g.get(f'{KVG}position') or inherited_pos
                    if e and e != ch:
                        item = {'e': e}
                        if pos:
                            item['p'] = pos
                        if g.get(f'{KVG}radical'):
                            item['r'] = g.get(f'{KVG}radical')
                        lst.append(item)
                    else:  # unnamed grouping (e.g. "top" half): look inside it
                        walk(g, pos)

            if top is not None:
                walk(top)
            comps[ch] = lst
    return strokes, comps


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--cache', required=True)
    ap.add_argument('--out', required=True)
    ap.add_argument('--dict-fa', default=os.environ.get('CN_DICT_FA', ''),
                    help='dict_fa.jsonl.gz with Persian glosses (default: $CN_DICT_FA)')
    args = ap.parse_args()
    t0 = time.time()
    out = args.out
    os.makedirs(os.path.dirname(out), exist_ok=True)
    tmp = out + '.tmp'
    if os.path.exists(tmp):
        os.remove(tmp)
    db = sqlite3.connect(tmp)
    db.executescript(SCHEMA)

    log('parsing JMdict…')
    ents, entries = parse_jmdict(os.path.join(args.cache, 'JMdict_e_examp.gz'))
    log(f'{len(entries)} entries, {len(ents)} tag codes ({time.time() - t0:.0f}s)')
    db.executemany('INSERT INTO tag VALUES(?,?)', sorted(ents.items()))
    jlpt = load_jlpt_vocab(args.cache)
    try:
        boundaries = boundary_readings(args.cache)  # (kanji form, reading) -> reading with '|' marks
    except (OSError, StopIteration) as e:
        log('WARNING no JmdictFurigana, romaji without morpheme boundaries:', e)
        boundaries = {}
    log(f'{len(boundaries)} readings with morpheme boundaries')

    dict_fa = {}
    if args.dict_fa:
        dict_fa = {r['id']: r for r in read_fa_jsonl(args.dict_fa)}
        log(f'{len(dict_fa)} entries with Persian glosses from {os.path.basename(args.dict_fa)}')
    fa_rows, fa_used, fa_stale = [], 0, 0
    entry_rows, form_rows, sense_rows, ex_rows = [], [], [], []
    gloss_fts, romaji_fts = [], []
    heads = []
    no_romaji = 0
    for e in entries:
        seq = e['seq']
        all_pri = [p for k in e['kanji'] for p in k['pri']] + [p for r in e['kana'] for p in r['pri']]
        common, rank = rank_of(all_pri)
        is_v5u = any(p.startswith('v5u') or p in ('v4h', 'v2h-s', 'v2h-k') for s in e['senses'] for p in s['pos'])
        for i, k in enumerate(e['kanji']):
            form_rows.append((seq, 0, i, k['text'], ','.join(k['info']) or None, ','.join(k['pri']) or None,
                              None, None))
        romajis = []
        for i, r in enumerate(e['kana']):
            spell = r['text']
            if boundaries and not r['nokanji']:
                # the boundary marks of the first spelling this reading applies to (小売 こ|うり)
                for k in (r['restr'] or [k['text'] for k in e['kanji']]):
                    if (k, spell) in boundaries:
                        spell = boundaries[(k, spell)]
                        break
            rom = reading_to_hepburn(spell, is_verb=is_v5u) if is_kana(r['text']) else None
            if rom is None:
                no_romaji += 1
            romajis.append(rom)
            if spell != r['text']:
                romajis.append(reading_to_hepburn(r['text'], is_verb=is_v5u))  # also findable as kōri
            restr = '|'.join(r['restr']) or ('-' if r['nokanji'] else None)
            form_rows.append((seq, 1, i, r['text'], ','.join(r['info']) or None, ','.join(r['pri']) or None,
                              restr, rom))
        kanji0 = e['kanji'][0]['text'] if e['kanji'] else None
        kana0 = e['kana'][0]['text']
        entry_rows.append((seq, common, rank, jlpt.get(seq)))
        heads.append((seq, kanji0))
        glosses = []
        fa = None
        fr = dict_fa.get(seq)
        if fr is not None:
            # used only while the English is the one that was translated and the row is still valid
            if fr['h'] == senses_hash(e['senses']) and not validate_fa({'s': e['senses']}, fr['fa']):
                fa = fr['fa']
                fa_used += 1
                fa_rows.append((seq, normalize_search(' ؛ '.join(fa))))
            else:
                fa_stale += 1
        for si, s in enumerate(e['senses']):
            sense_rows.append((seq, si, ','.join(s['pos']) or None, ','.join(s['misc']) or None,
                               ','.join(s['field']) or None, ','.join(s['dial']) or None, s['info'] or None,
                               '; '.join(s['gloss']), '|'.join(s['xref']) or None, '|'.join(s['ant']) or None,
                               '|'.join(s['stagk']) or None, '|'.join(s['stagr']) or None,
                               '|'.join(s['lsource']) or None, fa[si] if fa else None))
            glosses.extend(s['gloss'])
            for ex in s['examples']:
                ex_rows.append((seq, si, ex['text'], ex['ja'], ex['en'], ex['src']))
        gloss_fts.append((seq, ' ; '.join(glosses)))
        romaji_fts.append((seq, ' '.join(sorted({fold_romaji(r) for r in romajis if r}))))

    db.executemany('INSERT INTO entry VALUES(?,?,?,?)', entry_rows)
    db.executemany('INSERT INTO form VALUES(?,?,?,?,?,?,?,?)', form_rows)
    db.executemany('INSERT INTO sense VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)', sense_rows)
    db.executemany('INSERT INTO fa_gloss VALUES(?,?)', fa_rows)
    log(f'persian glosses: {fa_used} entries used, {fa_stale} skipped (English changed since translation)')
    db.executemany('INSERT INTO example VALUES(?,?,?,?,?,?)', ex_rows)
    db.executemany('INSERT INTO gloss_fts(rowid, gloss) VALUES(?,?)', gloss_fts)
    db.executemany('INSERT INTO romaji_fts(rowid, romaji) VALUES(?,?)', romaji_fts)
    log(f'jmdict rows: entries={len(entry_rows)} forms={len(form_rows)} senses={len(sense_rows)} '
        f'examples={len(ex_rows)} jlpt-tagged={sum(1 for r in entry_rows if r[3])} kana-without-romaji={no_romaji}')

    log('parsing KANJIDIC2…')
    kd_header, kd = parse_kanjidic(os.path.join(args.cache, 'kanjidic2.xml.gz'))
    kjlpt = {}
    kj_path = os.path.join(args.cache, 'kanji.json')
    if os.path.exists(kj_path):
        with open(kj_path, encoding='utf-8') as f:
            for ch, v in json.load(f).items():
                if v.get('jlpt_new'):
                    kjlpt[ch] = int(v['jlpt_new'])
    log('parsing KanjiVG…')
    strokes, comps = parse_kanjivg(os.path.join(args.cache, 'kanjivg-main.zip'))
    kfa = {}
    kfa_path = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'kanji_fa.json')
    if os.path.exists(kfa_path):
        with open(kfa_path, encoding='utf-8') as f:
            kfa = json.load(f)
    kanji_rows = []
    for ch, v in kd.items():
        # CJK compatibility ideographs (e.g. U+FA45 海, grade-10 variants) have no English meanings in
        # KANJIDIC2: borrow the English and Persian of the unified kanji they normalise to.
        base = unicodedata.normalize('NFKC', ch)
        meanings = v['meanings'] or (kd[base]['meanings'] if base != ch and base in kd else [])
        fa = kfa.get(ch) or (kfa.get(base) if base != ch else None)
        kanji_rows.append((ch, '; '.join(meanings), '、'.join(v['on']), '、'.join(v['kun']),
                           '、'.join(v['nanori']) or None, v['strokes'], v['grade'], v['freq'], kjlpt.get(ch),
                           v['radical'], json.dumps(comps.get(ch, []), ensure_ascii=False) if ch in comps else None,
                           '؛ '.join(fa) if fa else None))
    db.executemany('INSERT INTO kanji VALUES(?,?,?,?,?,?,?,?,?,?,?,?)', kanji_rows)
    db.executemany('INSERT INTO stroke VALUES(?,?)',
                   [(ch, zlib.compress(json.dumps({'d': d, 'n': n}, separators=(',', ':')).encode(), 9))
                    for ch, (d, n) in strokes.items()])
    log(f'kanji={len(kanji_rows)} persian={sum(1 for r in kanji_rows if r[-1])} strokes={len(strokes)} jlpt-kanji={len(kjlpt)}')

    # common words per kanji (for the academy), best ranked first
    log('kanji → words…')
    per_kanji: dict[str, list] = defaultdict(list)
    kset = set(kd)
    for (seq, common, rank, jl), (_, kanji0) in zip(entry_rows, heads):
        if not kanji0 or not common:
            continue
        for ch in set(kanji0):
            if ch in kset:
                per_kanji[ch].append((rank, len(kanji0), seq))
    kw_rows = []
    for ch, lst in per_kanji.items():
        lst.sort()
        for i, (_, _, seq) in enumerate(lst[:24]):
            kw_rows.append((ch, i, seq))
    db.executemany('INSERT INTO kanji_word VALUES(?,?,?)', kw_rows)

    meta = {
        'schema_version': str(SCHEMA_VERSION),
        'built_at': time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime()),
        'jmdict_entries': str(len(entry_rows)),
        'dict_fa_entries': str(fa_used),
        'kanjidic2_version': f"{kd_header.get('file_version')} / {kd_header.get('database_version')} / {kd_header.get('date_of_creation')}",
        'sources': json.dumps(json.load(open(os.path.join(args.cache, 'sources.json')))
                              if os.path.exists(os.path.join(args.cache, 'sources.json')) else {}),
    }
    db.executemany('INSERT INTO meta VALUES(?,?)', meta.items())
    db.commit()
    for t in ('gloss_fts', 'romaji_fts'):
        db.execute(f"INSERT INTO {t}({t}) VALUES('optimize')")
    db.commit()
    db.execute('ANALYZE')
    db.commit()
    db.execute('VACUUM')
    db.close()
    os.replace(tmp, out)
    log(f'wrote {out} ({os.path.getsize(out) / 1e6:.1f} MB) in {time.time() - t0:.0f}s')


if __name__ == '__main__':
    main()
