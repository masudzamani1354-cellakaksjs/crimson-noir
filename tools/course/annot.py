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
WATCH = {'明日', '何時', '一日', '方', '上手', '下手', '大事', '今朝', '何人', '何日', '日本', '家', '何', '中', '生', '分', '間',
         '後', '上', '下', '色', '風', '物', '月', '日', '年', '時', '空', '米', '柄', '行', '今', '数', '主', '金'}
# Standalone words whose Sudachi default is the formal/rare reading; the everyday reading is used instead.
DEFAULT = {'私': 'わたし'}
# Kanji whose okurigana does not decide the reading (辛い から/つらい, 開く あく/ひらく, 空く あく/すく, 止める とめる/やめる,
# 入る はいる/いる, 怒る おこる/いかる, 抱く だく/いだく): always braced by hand.
AMBIG = set('辛開空止入怒抱描捕')
COUNTER_RISK = set('かきくけこさしすせそたちつてとはひふへほ')  # sokuon/rendaku after a numeral (一回 いっかい, 三本 さんぼん)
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
        for idx, (s, rf, p0, p1, a, b) in enumerate(merged):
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
            # hand-braced runs that together cover every kanji of the token (一万{いちまん}三千{さんぜん} as one
            # Sudachi token 一万三千): keep each hand reading as written instead of Sudachi's reading of the whole
            inside = sorted((fa, fb, r) for fa, fb, r in forced_spans if fa >= a and fb <= b)
            cov = {i for fa, fb, _ in inside for i in range(fa, fb)}
            if inside and not any(r in forced for r in runs) and all(i in cov for i in range(a, b) if KRUN.match(plain[i])):
                ann, i = '', a
                for fa, fb, r in inside:
                    ann += plain[i:fa] + f'{plain[fa:fb]}{{{r}}}'
                    i = fb
                res.append((s, ann + plain[i:b], p0, p1))
                continue
            if all(r in forced for r in runs) and len(runs) == len([1 for x in KRUN.finditer(s)]):
                ann = BRACED.sub(lambda mm: mm[0], ''.join(f'{x}{{{forced[x]}}}' if KRUN.fullmatch(x) else x for x in re.findall(f'[{KANJI}]+|[^{KANJI}]+', s)))
                res.append((s, ann, p0, p1))
                continue
            unforced = [r for r in runs if r not in forced]
            if not forced and s in DEFAULT:
                res.append((s, f'{s}{{{DEFAULT[s]}}}', p0, p1))
                continue
            risky_num = p1 == '数詞' and idx + 1 < len(merged) and KRUN.search(merged[idx + 1][0]) and hira(merged[idx + 1][1])[:1] in COUNTER_RISK
            risky_num = risky_num or (p1 == '数詞' and idx > 0 and merged[idx - 1][3] == '数詞')
            prev_num = idx > 0 and merged[idx - 1][3] == '数詞' and hira(rf)[:1] in COUNTER_RISK
            if risky_num or prev_num or (s in WATCH and p0 != '接尾辞') or any(ch in AMBIG for r in unforced for ch in r if len(r) == 1):
                raise ValueError(f'{where}: write the reading of «{s}» by hand (context-dependent) in {text!r}')
            al = self._align(s, hira(rf), forced)
            if al is None:
                raise ValueError(f'{where}: no confirmed reading for «{s}» (Sudachi {rf}) in {text!r}')
            ann = ''.join(f'{x}{{{r}}}' if r is not None else x for x, r in al)
            res.append((s, ann.replace('言{ゆ}', '言{い}'), p0, p1))  # 言う: Sudachi gives the spoken ゆう; written いう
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
