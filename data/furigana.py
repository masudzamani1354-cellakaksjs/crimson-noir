"""Morpheme boundaries for romaji, from JmdictFurigana.

Modified Hepburn writes a long vowel (ō, ū) only inside one morpheme. A plain kana reading does
not show where the morphemes are: こうり is kōri (行李, one morpheme) or kouri (小売 = 小 こ + 売 うり).
JmdictFurigana (Doublevil/JmdictFurigana, CC BY-SA 4.0, derived from JMdict) aligns every JMdict
kanji form with its reading kanji by kanji, which gives the boundaries:

  * a '|' goes before every kanji segment (except the first): 小|売 -> こ|うり, その|上 -> その|うえ.
    No '|' before trailing okurigana or other kana (お早う = おはよう stays ohayō, 目出度う = medetō);
  * inside ONE kanji, a u-syllable + う is joined to ū when that kanji's reading is a KANJIDIC
    on'yomi (空 くう = kū; rendaku allowed: 人数 ずう = zū, 一日中 じゅう = jū). A reading that is not
    an on'yomi was checked by hand: in JmdictFurigana 2026-11-25 there are 37 such (kanji, reading)
    pairs and only 湖 みずうみ (水 + 海) spans two morphemes; the rest are single morphemes written
    with ū in every Hepburn dictionary (夕 ゆう yū, 姑 しゅうと shūto, 閏 うるう urū, 腔 くう kū,
    廿 にじゅう nijū, 々 repeating an on'yomi ...). So only the listed SPLIT_INSIDE readings get a '|'.

`marked_reading()` returns the reading with those '|' marks; data/hepburn.py never merges a vowel
across a '|'. Used by build_dict.py (dictionary romaji column) and gen_reading_tables.py (the
engine's boundary table).
"""
from __future__ import annotations

import gzip
import json
import os
import re
import tarfile

from hepburn import kana_to_hepburn, to_katakana

_VOICED = str.maketrans('ガギグゲゴザジズゼゾダヂヅデドバビブベボパピプペポ',
                        'カキクケコサシスセソタチツテトハヒフヘホハヒフヘホ')
# rendaku: ジ/ズ also come from チ/ツ (中 ちゅう -> 一日中 じゅう, 通 つう -> 融通 ずう)
_VOICED_ALT = str.maketrans('ジズ', 'チツ')
# Single-kanji readings that are two morphemes (u-syllable + う inside one kanji); see the docstring.
SPLIT_INSIDE = {('湖', 'みずうみ'): 'みず|うみ'}
_KANJI = re.compile(r'[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff々〆ヶ]')


def load_furigana(cache: str) -> list[dict]:
    """JmdictFurigana.json from the cache (plain file or the release .tar.gz)."""
    p = os.path.join(cache, 'JmdictFurigana.json')
    if os.path.exists(p):
        with open(p, encoding='utf-8-sig') as f:
            return json.load(f)
    tgz = os.path.join(cache, 'JmdictFurigana.json.tar.gz')
    with tarfile.open(tgz, 'r:gz') as t:
        m = next(x for x in t.getmembers() if x.name.endswith('JmdictFurigana.json'))
        return json.loads(t.extractfile(m).read().decode('utf-8-sig'))


def load_onyomi(cache: str) -> dict[str, set[str]]:
    """kanji -> set of KANJIDIC2 on'yomi (katakana, unvoiced first mora, no '-' marks)."""
    import xml.etree.ElementTree as ET
    with gzip.open(os.path.join(cache, 'kanjidic2.xml.gz'), 'rb') as f:
        data = f.read()
    start = data.find(b']>')
    if start != -1 and start < 200_000:
        data = data[start + 2:]
    out: dict[str, set[str]] = {}
    for el in ET.fromstring(data).iter('character'):
        lit = el.findtext('literal')
        ons = {_unvoice(r.text.replace('-', '')) for r in el.iter('reading') if r.get('r_type') == 'ja_on' and r.text}
        if ons:
            out[lit] = ons
    return out


def _unvoice(kata: str) -> str:
    return kata[:1].translate(_VOICED) + kata[1:] if kata else kata


def is_onyomi(kanji: str, reading: str, onyomi: dict[str, set[str]]) -> bool:
    k = to_katakana(reading)
    ons = onyomi.get(kanji, ())
    return _unvoice(k) in ons or (k[:1].translate(_VOICED_ALT) + k[1:]) in ons


def has_inner_uu(rt: str) -> bool:
    """u-syllable followed by う inside the reading (くう, ゆう, みずうみ)."""
    return any(i > 0 and ch in 'うウ' and (kana_to_hepburn(rt[:i]) or '').endswith('u') for i, ch in enumerate(rt))


def _split_uu(rt: str, kanji: str, onyomi: dict[str, set[str]]) -> str:
    """Reading of one kanji with a '|' where it spans two morphemes (see SPLIT_INSIDE)."""
    if not has_inner_uu(rt) or is_onyomi(kanji, rt, onyomi):
        return rt
    return SPLIT_INSIDE.get((kanji, rt), rt)


def marked_reading(entry: dict, onyomi: dict[str, set[str]]) -> str:
    """JmdictFurigana entry -> reading with morpheme-boundary marks ('|')."""
    parts: list[str] = []
    for i, seg in enumerate(entry['furigana']):
        rt = seg.get('rt')
        ruby = seg['ruby']
        if rt:
            if len(ruby) == 1 and _KANJI.match(ruby):
                rt = _split_uu(rt, ruby, onyomi)
            if parts:
                parts.append('|')
            parts.append(rt)
        else:
            parts.append(ruby)
    return ''.join(parts)


def boundary_readings(cache: str) -> dict[tuple[str, str], str]:
    """(kanji form, plain hiragana reading) -> marked reading, only where the marks change the
    Hepburn spelling (so the table stays small)."""
    onyomi = load_onyomi(cache)
    out: dict[tuple[str, str], str] = {}
    for e in load_furigana(cache):
        text, reading = e['text'], e['reading']
        if not _KANJI.search(text):
            continue
        marked = marked_reading(e, onyomi)
        if marked.replace('|', '') != reading:
            continue  # alignment does not reproduce the reading: skip rather than guess
        plain = kana_to_hepburn(reading)
        split = kana_to_hepburn(marked)
        if plain is None or split is None or plain == split:
            continue
        out[(text, reading)] = marked
    return out


if __name__ == '__main__':
    import sys
    t = boundary_readings(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), '.cache'))
    print(len(t))
    for k in ['小売', '湖', '子牛', 'その上', '里親', '人数', '空', 'お早う', '目出度う', '格好']:
        print(k, [(r, m, kana_to_hepburn(m)) for (t2, r), m in t.items() if t2 == k])
