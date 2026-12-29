#!/usr/bin/env python3
"""Checks a hand-written Latin reading (Finglish, fa_writing.py style: sh kh gh zh ch, ā, e/o, ' for ع/ء) against its
Persian spelling: the Latin must be the Persian letters read one by one (each letter → the sounds it can stand for),
with short vowels (a e o), an ezafe/linking -ye and ' allowed between letters, a consonant allowed twice (tashdid is
not written), spaces/hyphens/punctuation ignored. It catches a missing or extra word, a wrong consonant and a wrong
long vowel; it cannot judge a short vowel (Persian does not write them) — those are written by hand and checked
against the references named in the source files.

    python3 finglish_check.py 'خیلی ممنون.' 'kheyli mamnun.'      → ok / the first place it stops matching
"""
import sys
import unicodedata

L = {
    'ا': ['ā', 'a', 'e', 'o', ''], 'آ': ['ā'], 'أ': ["'", 'a', ''], 'إ': ['e', ''], 'ء': ["'", ''], 'ئ': ["'", 'y', 'e', ''],
    'ؤ': ["'", 'o', ''], 'ب': ['b'], 'پ': ['p'], 'ت': ['t'], 'ث': ['s'], 'ج': ['j'], 'چ': ['ch'], 'ح': ['h'], 'خ': ['kh'],
    'د': ['d'], 'ذ': ['z'], 'ر': ['r'], 'ز': ['z'], 'ژ': ['zh'], 'س': ['s'], 'ش': ['sh'], 'ص': ['s'], 'ض': ['z'], 'ط': ['t'],
    'ظ': ['z'], 'ع': ["'", ''], 'غ': ['gh'], 'ق': ['gh'], 'ف': ['f'], 'ک': ['k'], 'ك': ['k'], 'گ': ['g'], 'ل': ['l'],
    'م': ['m'], 'ن': ['n'], 'و': ['v', 'u', 'o', 'ow', 'w', ''], 'ه': ['h', 'e', 'a', ''], 'ة': ['at', 'e'],
    'ی': ['y', 'i', 'iy', 'ey', 'e', ''], 'ي': ['y', 'i', 'iy', 'ey', 'e', ''],
    'ً': ['n'], 'ٔ': ['ye', 'e', ''], 'ٰ': ['ā'], 'ى': ['ā', 'a'],
}
FILL = ['', 'a', 'e', 'o', 'ye', "'", 'y']
SKIP = set(' \u200c\u200d-.,;/!?؟،؛:«»"()…—') | {chr(c) for c in range(0x064c, 0x0653)}  # harakat (not tanvin ً)


def _letters(fa):
    return [c for c in unicodedata.normalize('NFC', fa) if c not in SKIP and c != 'ـ']


def _latin(lat):
    return ''.join(c for c in lat.lower() if c not in SKIP)


def check(fa, lat):
    """None when the Latin reading fits the spelling, else a short reason."""
    ls, t = _letters(fa), _latin(lat)
    for c in ls:
        if c not in L:
            return f'unknown letter {c!r}'
    n = len(t)
    # reach[i] = Latin positions reachable after reading i letters (with fillers after each letter)
    reach = {0}
    best = 0
    for i, c in enumerate(ls):
        nxt = set()
        for j in reach:
            for f in FILL:  # a short vowel / linking sound before this letter (word start: initial vowel is in ا)
                if not t.startswith(f, j):
                    continue
                j1 = j + len(f)
                for a in L[c]:
                    if t.startswith(a, j1):
                        j2 = j1 + len(a)
                        nxt.add(j2)
                        if a and a not in ('ā',) and t.startswith(a, j2):  # tashdid: consonant twice
                            nxt.add(j2 + len(a))
        if not nxt:
            return f'stops at letter {i + 1} «{c}» (Latin so far: {t[:max(reach)]!r}|{t[max(reach):]!r})'
        reach = nxt
        best = max(reach)
    for j in reach:
        for f in FILL:
            if j + len(f) == n and t.startswith(f, j):
                return None
    return f'Latin goes on after the spelling ends: {t[:best]!r}|{t[best:]!r}'


if __name__ == '__main__':
    r = check(sys.argv[1], sys.argv[2])
    print('ok' if r is None else r)
    sys.exit(0 if r is None else 1)
