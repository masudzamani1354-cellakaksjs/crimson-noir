#!/usr/bin/env python3
"""Reading annotator for course content written as plain Japanese (tools/course/content/conv/*.txt and new lesson
sources). It proposes readings with SudachiPy (sudachidict_core) and keeps ONLY those that JmdictFurigana confirms for
that kanji run (the same check the build runs); anything it cannot confirm stops with an error, so nothing is guessed.

Hand-written readings win: a kanji run already written 漢字{かな} keeps that reading. Words whose reading depends on
context and that Sudachi is known to misread (WATCH, numerals + counters) are never annotated automatically: they must
be written with braces by hand, otherwise the annotator stops and names them.

Two output styles:
  jatok — the course notation (tokens separated by spaces, ^ before the particles は/へ/を), used for Japanese that the
          Persian-speaker side teaches;
  jtext — Japanese UI text of the Japanese-speaker side: 漢字{かな} on every kanji run, no spaces.

    python3 tools/course/annot.py <JmdictFurigana.json> jatok|jtext 'text' ...
"""
import json, pathlib, re, sys

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[0] / 'academy'))
from jatok import ReadingCheck  # noqa: E402

KANJI = '\u3400-\u9fff\uf900-\ufaff々〆ヵヶ'
KRUN = re.compile(f'[{KANJI}]+')
BRACED = re.compile(f'([{KANJI}]+)\\{{([^}}]*)\\}}')
# Words Sudachi reads by dictionary frequency, not by context: always hand-annotated.
WATCH = {'明日', '何時', '一日', '今日', '昨日', '方', '上手', '下手', '人気', '大事', '一人', '二人', '大人', '今朝', '今年',
         '何人', '何日', '日本', '私', '生', '中', '後', '前', '間', '風', '色', '物', '者', '家', '分', '上', '下',
         '何', '空', '気', '本', '所',
         '外', '内', '時', '日', '月', '年', '人', '米', '柄', '数', '今'}
_tok = None


def tokenizer():
    global _tok
    if _tok is None:
        from sudachipy import dictionary, tokenizer as T
        import warnings
        warnings.simplefilter('ignore', DeprecationWarning)
        _tok = (dictionary.Dictionary(dict='core').create(), T.Tokenizer.SplitMode.C)
    return _tok


def hira(s):
    return ''.join(chr(ord(c) - 0x60) if 'ァ' <= c <= 'ヶ' else c for c in s)


class Annot:
    def __init__(self, jf_path):
        self.chk = ReadingCheck(jf_path)
        self.watch_hits = []

    def _align(self, surface, reading, forced):
        """Split `reading` over the kanji runs of `surface` (kana parts literal); forced runs use their reading.
        Returns [(segment, reading_or_None)] or None."""
        parts = re.findall(f'[{KANJI}]+|[^{KANJI}]+', surface)
        out = []

        def rec(i, pos):
            if i == len(parts):
                return pos == len(reading)
            p = parts[i]
            if not KRUN.fullmatch(p):
                if reading.startswith(hira(p), pos):
                    out.append((p, None))
                    if rec(i + 1, pos + len(p)):
                        return True
                    out.pop()
                return False
            if p in forced:
                r = forced[p]
                if reading.startswith(r, pos):
                    out.append((p, r))
                    if rec(i + 1, pos + len(r)):
                        return True
                    out.pop()
                return False
            for j in range(pos + 1, len(reading) + 1):
                r = reading[pos:j]
                if self.chk.ok(p, r):
                    out.append((p, r))
                    if rec(i + 1, j):
                        return True
                    out.pop()
            return False
        return out if rec(0, 0) else None

    def tokens(self, text, where=''):
        """[(surface, annotated, pos0, pos1)] for one plain/partly braced Japanese string."""
        forced_spans = []
        plain, last = '', 0
        for m in BRACED.finditer(text):  # spaces only separate words (they never join two kanji runs)
            plain += text[last:m.start()].replace(' ', '')
            forced_spans.append((len(plain), len(plain) + len(m[1]), m[2]))
            plain += m[1]
            last = m.end()
        plain += text[last:].replace(' ', '')
        if '{' in plain or '}' in plain:
            raise ValueError(f'{where}: stray brace in {text!r}')
        tk, mode = tokenizer()
        ms, pos = [], 0
        for m in tk.tokenize(plain, mode):
            s = m.surface()
            ms.append([s, m.reading_form(), m.part_of_speech()[0], m.part_of_speech()[1], pos, pos + len(s)])
            pos += len(s)
        merged = []  # a hand-braced run that crosses token boundaries becomes one token
        for x in ms:
            if merged and any(fa < merged[-1][5] < fb for fa, fb, _ in forced_spans):
                y = merged[-1]
                merged[-1] = [y[0] + x[0], y[1] + x[1], y[2] if y[2] != '名詞' or y[3] != '数詞' else '名詞', '*', y[4], x[5]]
            else:
                merged.append(x)
        res = []
        for s, rf, p0, p1, a, b in merged:
            if not KRUN.search(s):
                res.append((s, s, p0, p1))
                continue
            forced = {}
            for fa, fb, r in forced_spans:
                if fa >= a and fb <= b:
                    forced[plain[fa:fb]] = r
                elif fa < b and fb > a:  # a braced run crosses a token boundary: keep the hand reading whole
                    forced[plain[fa:fb]] = r
            runs = KRUN.findall(s)
            if all(r in forced for r in runs) and len(runs) == len([1 for x in KRUN.finditer(s)]):
                ann = BRACED.sub(lambda mm: mm[0], ''.join(f'{x}{{{forced[x]}}}' if KRUN.fullmatch(x) else x for x in re.findall(f'[{KANJI}]+|[^{KANJI}]+', s)))
                res.append((s, ann, p0, p1))
                continue
            unforced = [r for r in runs if r not in forced]
            if p1 == '数詞' or any(r in WATCH for r in unforced) or (s in WATCH):
                raise ValueError(f'{where}: write the reading of «{s}» by hand (context-dependent) in {text!r}')
            al = self._align(s, hira(rf), forced)
            if al is None:
                raise ValueError(f'{where}: no confirmed reading for «{s}» (Sudachi {rf}) in {text!r}')
            res.append((s, ''.join(f'{x}{{{r}}}' if r is not None else x for x, r in al), p0, p1))
        return res

    def jtext(self, text, where=''):
        return ''.join(a for _, a, _, _ in self.tokens(text, where))

    def jatok(self, text, where=''):
        toks = self.tokens(text, where)
        out = []
        prev_pos = None
        for s, a, p0, p1 in toks:
            if s.isspace():
                continue
            if p0 == '補助記号' or s in '。、！？!?「」『』（）…':
                out.append(a)
                prev_pos = None
                continue
            if p0 == '助詞' and s in ('は', 'を', 'へ'):
                out.append('^' + a)
                prev_pos = p0
                continue
            attach = out and prev_pos in ('動詞', '形容詞', '助動詞') and (
                p0 == '助動詞' and s not in ('です', 'だ', 'でしょう', 'だろう', 'らしい', 'みたい', 'よう')
                or (p0 == '助詞' and p1 == '接続助詞' and s in ('て', 'で', 'ば', 'たり', 'だり')))
            attach = attach or (out and p0 == '接尾辞' and prev_pos not in (None,))
            if attach and not out[-1].startswith('^'):
                out[-1] += a
            else:
                out.append(a)
            prev_pos = p0 if p0 != '接尾辞' else prev_pos
        j = []
        for x in out:
            if j and x == 'で' and j[-1] == 'の':
                j[-1] = 'ので'
            else:
                j.append(x)
        return ' '.join(j)


if __name__ == '__main__':
    A = Annot(sys.argv[1])
    for t in sys.argv[3:]:
        try:
            print(getattr(A, sys.argv[2])(t))
        except ValueError as e:
            print('ERR', e)
