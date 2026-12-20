#!/usr/bin/env python3
"""Generate app/lib/romaji/reading_tables.g.dart: the romaji engine's boundary and ambiguity tables.

  python3 data/gen_reading_tables.py DICT_SQLITE CACHE_DIR > app/lib/romaji/reading_tables.g.dart

1. boundaryReadings: kanji form -> readings with morpheme-boundary marks ('|'), only for words
   whose Hepburn changes with the marks (小売 こ|うり = kouri, not kōri). Source: JmdictFurigana
   (see data/furigana.py) + KANJIDIC2 on'yomi.

2. ambiguousReadings: kanji form -> every frequency-marked JMdict reading of that form, when there
   are two or more (生物 せいぶつ / なまもの, 開く ひらく / あく, 明日 あした / あす / みょうにち).
   A (kanji form, reading) pair counts when BOTH carry a JMdict priority tag (ke_pri and re_pri:
   news/ichi/spec/gai/nf), the reading applies to that form (re_restr) and neither is marked
   ok/ik/rk/sk (outdated, irregular, rarely used, search-only). Requiring ke_pri keeps out readings
   that are common only with another spelling of the same entry (本 is not もと: that entry's
   common spelling is 元). Readings from different entries are merged.
   Each reading carries a part-of-speech class so the engine keeps only readings that fit what the
   analyzer saw (人 as a noun is ひと, as a suffix じん/にん):
     N nominal (nouns, pronouns, na/no-adjectives, adverbs, expressions, interjections, conjunctions)
     V verb   A i-adjective   S suffix/counter   P prefix
   Order: most frequent first (nf rank, then other common tags, then the rest).

3. idiomOnlyReadings: verb readings in the ambiguity table that JMdict marks as used only in fixed
   expressions (sense note "mainly used in fixed expressions ..."): 入る いる. A standalone 入る /
   入って / 入った is はいる; いる stays a candidate only after a verb stem (聞き入る, when the analyzer
   splits it) or after the start of a JMdict expression that reads 入 as い (念の入った, 堂に入る,
   手に入る). Value: the lemma's reading -> those expression prefixes (text before 入).
   The detected set must equal IDIOM_ONLY_EXPECTED, so a JMdict change is reviewed, not absorbed.
"""
from __future__ import annotations

import os
import re
import sqlite3
import sys
from collections import defaultdict

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from furigana import boundary_readings  # noqa: E402

BAD_INFO = {'ok', 'ik', 'rk', 'sk', 'ok', 'ik', 'rk', 'sk'}
KANJI = re.compile(r'[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff々]')
COMMON = {'news1', 'ichi1', 'spec1', 'spec2', 'gai1'}


def bad(info: str | None) -> bool:
    return any(c.lower() in BAD_INFO for c in (info or '').split(',') if c)


def pos_class(code: str) -> str:
    if re.match(r'^(v1|v5|vk|vs-i|vs-s|vs-c|vz|v2|v4|vn|vr)', code):
        return 'V'
    if code.startswith('adj-i') or code in ('adj-ku', 'adj-shiku', 'adj-kari'):
        return 'A'
    if code in ('suf', 'n-suf', 'ctr'):
        return 'S'
    if code in ('pref', 'n-pref'):
        return 'P'
    if code in ('aux', 'aux-v', 'aux-adj', 'prt', 'cop', 'vi', 'vt', 'unc'):
        return ''
    return 'N'


def rank(pri: str) -> int:
    tags = (pri or '').split(',')
    nf = [int(t[2:]) for t in tags if t.startswith('nf') and t[2:].isdigit()]
    if nf:
        return min(nf)
    if any(t in COMMON for t in tags):
        return 49
    return 60


def ambiguous(db: sqlite3.Connection) -> dict[str, list[tuple[str, str]]]:
    classes: dict[int, str] = {}
    for eid, pos in db.execute('SELECT entry_id, pos FROM sense'):
        s = classes.get(eid, '')
        for c in (pos or '').split(','):
            k = pos_class(c)
            if k and k not in s:
                s += k
        classes[eid] = s
    readings: dict[int, list[tuple[str, str | None, str | None, str | None]]] = defaultdict(list)
    for eid, text, info, pri, restr in db.execute(
            'SELECT entry_id, text, info, pri, restr FROM form WHERE kind=1 ORDER BY entry_id, ord'):
        readings[eid].append((text, info, pri, restr))
    per_form: dict[str, dict[str, list]] = defaultdict(dict)
    for eid, k, kinfo, kpri in db.execute('SELECT entry_id, text, info, pri FROM form WHERE kind=0'):
        if not kpri or bad(kinfo) or not KANJI.search(k):
            continue
        for text, info, pri, restr in readings[eid]:
            if not pri or bad(info) or restr == '-':
                continue
            if restr and k not in restr.split('|'):
                continue
            cur = per_form[k].get(text)
            cls = classes.get(eid, 'N') or 'N'
            if cur is None:
                per_form[k][text] = [rank(pri), cls]
            else:
                cur[0] = min(cur[0], rank(pri))
                cur[1] += ''.join(c for c in cls if c not in cur[1])
    out = {}
    for k, rs in per_form.items():
        if len(rs) < 2:
            continue
        out[k] = [(r, ''.join(sorted(v[1]))) for r, v in sorted(rs.items(), key=lambda x: (x[1][0], x[0]))]
    return out


IDIOM_NOTE = re.compile(r'(mainly|only|usu\.?) used in fixed expressions', re.I)
IDIOM_ONLY_EXPECTED = {('入る', 'いる')}
# Common idioms that read 入 as い but are not JMdict headwords: 念の入った / 念が入る (ねんのいった,
# ねんがいる), 佳境に入る (かきょうにいる, also はいる). They keep いる as a candidate (never forced).
IDIOM_EXTRA_PREFIXES = {('入る', 'いる'): ['念の', '念が', '佳境に']}


def idiom_only(db: sqlite3.Connection, amb: dict[str, list[tuple[str, str]]]) -> dict[str, dict[str, list[str]]]:
    """(kanji verb, reading) pairs of the ambiguity table whose entry says the reading is for fixed
    expressions, with every JMdict expression prefix that keeps that reading (see the module doc)."""
    found: dict[str, dict[str, list[str]]] = {}
    for k, rs in amb.items():
        if k[-1] not in 'うくぐすつぬぶむる':
            continue
        for r, cls in rs:
            if 'V' not in cls:
                continue
            q = ('SELECT DISTINCT s.entry_id, s.info FROM sense s JOIN form kf ON kf.entry_id=s.entry_id AND kf.kind=0 '
                 'JOIN form rf ON rf.entry_id=s.entry_id AND rf.kind=1 WHERE kf.text=? AND rf.text=? AND rf.pri IS NOT NULL')
            notes = [info for _, info in db.execute(q, (k, r))]
            if not any(IDIOM_NOTE.search(n or '') for n in notes):
                continue
            # the expression prefixes: JMdict spellings <prefix><stem><kana tail> read <...><r stem><tail>
            stem_k, okuri = k[:-1], k[-1]
            stem_r = r[:-1]
            tails = {okuri, 'った', 'って'} if okuri in 'るうつ' else {okuri}
            prefixes: set[str] = set()
            for (text,) in db.execute('SELECT DISTINCT text FROM form WHERE kind=0 AND text LIKE ?', (f'%{stem_k}%',)):
                i = text.rfind(stem_k)
                pre, tail = text[:i], text[i + len(stem_k):]
                # the verb itself (入る, 入った, 入って), not another word on the same kanji (入れる, 入り口)
                if not pre or tail not in tails:
                    continue
                for (rd,) in db.execute('SELECT f.text FROM form f JOIN form k ON k.entry_id=f.entry_id '
                                        'WHERE k.kind=0 AND k.text=? AND f.kind=1', (text,)):
                    if rd.endswith(stem_r + tail) and not any(
                            rd.endswith(o[:-1] + tail) for o, _ in rs if o != r and len(o) > len(r)):
                        prefixes.add(pre)
            prefixes.update(IDIOM_EXTRA_PREFIXES.get((k, r), []))
            found.setdefault(k, {})[r] = sorted(prefixes)
    got = {(k, r) for k, d in found.items() for r in d}
    if got != IDIOM_ONLY_EXPECTED:
        raise SystemExit(f'idiom-only readings changed: {sorted(got)} (expected {sorted(IDIOM_ONLY_EXPECTED)}); review them')
    return found


def dart_str(s: str) -> str:
    return "'" + s.replace('\\', '\\\\').replace("'", "\\'").replace('$', '\\$') + "'"


def main(db_path: str, cache: str) -> None:
    db = sqlite3.connect(db_path)
    amb = ambiguous(db)
    idiom = idiom_only(db, amb)
    bnd: dict[str, list[str]] = defaultdict(list)
    for (text, _), marked in sorted(boundary_readings(cache).items()):
        bnd[text].append(marked)
    w = sys.stdout.write
    w('// GENERATED by data/gen_reading_tables.py. Do not edit.\n')
    w('// Sources: JMdict (EDRDG, CC BY-SA 4.0), JmdictFurigana (Doublevil, CC BY-SA 4.0), KANJIDIC2 (EDRDG, CC BY-SA 4.0).\n')
    w('// ignore_for_file: lines_longer_than_80_chars\n\n')
    w("/// Kanji form -> readings (hiragana) with morpheme boundaries '|' where they change the Hepburn.\n")
    w('const Map<String, List<String>> boundaryReadings = {\n')
    for k in sorted(bnd):
        w(f"  {dart_str(k)}: [{', '.join(dart_str(m) for m in bnd[k])}],\n")
    w('};\n\n')
    w('/// Kanji form -> its frequency-marked JMdict readings (2+), most frequent first, with the\n')
    w('/// part-of-speech classes each reading has (N nominal, V verb, A i-adjective, S suffix/counter, P prefix).\n')
    w('const Map<String, List<(String, String)>> ambiguousReadings = {\n')
    for k in sorted(amb):
        w(f"  {dart_str(k)}: [{', '.join(f'({dart_str(r)}, {dart_str(c)})' for r, c in amb[k])}],\n")
    w('};\n\n')
    w('/// Verb readings JMdict marks as used only in fixed expressions (入る いる): lemma -> reading ->\n')
    w('/// the JMdict expression prefixes after which that reading stays a candidate (念の入った, 堂に入る).\n')
    w('const Map<String, Map<String, List<String>>> idiomOnlyReadings = {\n')
    for k in sorted(idiom):
        w(f'  {dart_str(k)}: {{\n')
        for r in sorted(idiom[k]):
            w(f"    {dart_str(r)}: [{', '.join(dart_str(p) for p in idiom[k][r])}],\n")
        w('  },\n')
    w('};\n')
    print(f'// boundary={len(bnd)} ambiguous={len(amb)} idiom-only={sum(len(d) for d in idiom.values())}', file=sys.stderr)


if __name__ == '__main__':
    main(sys.argv[1], sys.argv[2])
