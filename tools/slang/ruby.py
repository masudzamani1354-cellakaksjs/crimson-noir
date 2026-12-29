"""Furigana for the harder kanji in the slang packs' Japanese text (style rule 2026-12-27: plain words, furigana on
harder kanji). Markup: base《reading》, e.g. 口説《くど》く.

"Harder" = any kanji outside JLPT N5 (kanji-data, jlpt_new == 5). Readings are never guessed:
  1. SudachiPy (sudachidict_core) splits the sentence and proposes a reading per word;
  2. the word's furigana is taken from JmdictFurigana (text, reading) when that exact pair exists, else the word is
     split into kanji part + kana ending and the kanji part's reading must be a JmdictFurigana segment reading of
     that same kanji part somewhere in the dictionary.
A word that fails both checks gets no furigana (counted in the build report), never an unverified one.
"""
from __future__ import annotations

import json
import os
import re

KANJI = re.compile(r'[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff々〆ヶ]')


def hira(s: str) -> str:
    return ''.join(chr(ord(c) - 0x60) if 0x30A1 <= ord(c) <= 0x30F6 else c for c in s)


class Rubifier:
    def __init__(self, cache: str, furigana_entries: list[dict]):
        from sudachipy import dictionary  # maintenance-only dependency: pip install sudachipy sudachidict_core
        self.tok = dictionary.Dictionary().create()
        kj = json.load(open(os.path.join(cache, 'kanji.json'), encoding='utf-8'))
        self.easy = {k for k, v in kj.items() if v.get('jlpt_new') == 5}
        self.pairs: dict[tuple[str, str], list[dict]] = {}
        self.seg: set[tuple[str, str]] = set()
        for e in furigana_entries:
            self.pairs.setdefault((e['text'], e['reading']), e['furigana'])
            segs = e['furigana']
            # every contiguous run of kanji segments with readings: base -> reading
            for i in range(len(segs)):
                b, r = '', ''
                for s in segs[i:]:
                    if not s.get('rt'):
                        break
                    b += s['ruby']
                    r += s['rt']
                    self.seg.add((b, r))
        self.verified = 0
        self.skipped: list[str] = []
        from fix_ruby import Fixer  # compound / numeral+counter check (2026-12-29), same JmdictFurigana data
        self.fixer = Fixer(furigana_entries)

    def hard(self, s: str) -> bool:
        return any(KANJI.match(c) and c not in self.easy for c in s)

    def _word(self, surface: str, reading: str) -> str | None:
        segs = self.pairs.get((surface, reading))
        if segs:
            return ''.join(f"{s['ruby']}《{s['rt']}》" if s.get('rt') else s['ruby'] for s in segs)
        # kanji part + kana ending (口説く = 口説 + く)
        m = re.match(r'^(.*?[\u3400-\u9fff々〆ヶ])([\u3040-\u309f]*)$', surface)
        if not m:
            return None
        base, tail = m.group(1), m.group(2)
        if tail and not reading.endswith(tail):
            return None
        r = reading[: len(reading) - len(tail)] if tail else reading
        if KANJI.match(base[0]) and all(KANJI.match(c) for c in base) and (base, r) in self.seg:
            return f'{base}《{r}》{tail}'
        return None

    def annotate(self, text: str) -> str:
        out = []
        for m in self.tok.tokenize(text):
            s = m.surface()
            if not KANJI.search(s) or not self.hard(s):
                out.append(s)
                continue
            r = hira(m.reading_form())
            w = self._word(s, r)
            if w is None:
                self.skipped.append(s)
                out.append(s)
            else:
                self.verified += 1
                out.append(w)
        res = self.fixer.fix(''.join(out), 'build')
        assert re.sub(r'《[^》]*》', '', res) == text, (text, res)
        return res
