#!/usr/bin/env python3
"""Adds checked readings to a course source file written with plain Japanese (tools/course/annot.py does the work).
  ja_*.py (Persian-speaker side): a string literal that is pure Japanese → jatok notation; ⟦…⟧ inside Persian → jatok.
  fa_*.py (Japanese-speaker side): Japanese text outside ⟪…|…⟫ → jtext (漢字{かな}).
Literals that already carry readings on every kanji are left alone. Stops with the list of words to brace by hand.
    python3 tools/course/annot_py.py <JmdictFurigana.json> tools/course/content/ja_n1.py ...
"""
import io, pathlib, re, sys, tokenize

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from annot import Annot, KANJI  # noqa: E402

FA = re.compile('[\u0600-\u06ff]')
JA = re.compile('[\u3040-\u30ff\u3400-\u9fff]')
BARE = re.compile(f'[{KANJI}]+(?!\\{{)')


def needs(s):
    return bool(re.search(f'[{KANJI}](?![{KANJI}]*\\{{)', s))


def main(jf, files):
    A = Annot(jf)
    bad = []
    for f in files:
        p = pathlib.Path(f)
        side = p.name[:2]
        src = p.read_text(encoding='utf-8')
        out, last = [], 0
        lines = src.splitlines(keepends=True)
        offs = [0]
        for ln in lines:
            offs.append(offs[-1] + len(ln))
        for t in tokenize.generate_tokens(io.StringIO(src).readline):
            if t.type != tokenize.STRING:
                continue
            a = offs[t.start[0] - 1] + t.start[1]
            b = offs[t.end[0] - 1] + t.end[1]
            lit = src[a:b]
            q = lit[0]
            if lit[:1] not in '\'"' or lit[:3] in ("'''", '"""'):
                continue
            body = lit[1:-1]
            if not JA.search(body):
                continue
            where = f'{p.name}:{t.start[0]}'
            try:
                if side == 'ja':
                    if not FA.search(body) and needs(body):
                        new = A.jatok(body.replace('^', ''), where) if ' ' not in body.strip() or True else body
                    else:
                        new = re.sub('⟦([^⟧]+)⟧', lambda m: '⟦' + (A.jatok(m[1].replace('^', ''), where) if needs(m[1]) else m[1]) + '⟧', body)
                else:
                    parts = re.split('(⟪[^⟫]*⟫)', body)
                    new = ''.join(x if x.startswith('⟪') or not needs(x) else A.jtext(x, where) for x in parts)
            except ValueError as e:
                bad.append(str(e))
                continue
            out.append(src[last:a] + q + new + q)
            last = b
        out.append(src[last:])
        p.write_text(''.join(out), encoding='utf-8')
    return bad


if __name__ == '__main__':
    b = main(sys.argv[1], sys.argv[2:])
    if b:
        print('\n'.join(b))
        sys.exit(1)
