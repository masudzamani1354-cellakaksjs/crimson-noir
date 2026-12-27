"""Shared helpers for the Persian JMdict glosses (tools/dict_fa).

Data files (JSON Lines, gzip):
  entries.jsonl.gz   {"id": seq, "w": headword, "r": reading, "h": hash, "jlpt": n|null, "rank": n,
                      "s": [{"pos": [...], "misc": [...], "gloss": [...]}]}       one per selected entry
  dict_fa.jsonl.gz   {"id": seq, "h": hash, "fa": ["sense 1", ...], "m": model}   the translations (the pack)

`h` is a hash of the entry's English senses: a translation is used only while its hash matches the current
JMdict entry, so an entry whose English changed upstream is translated again instead of showing stale Persian.
"""
from __future__ import annotations

import gzip
import hashlib
import json
import os
import re
import unicodedata

PRIORITY_CODES = {'news1', 'ichi1', 'spec1', 'spec2', 'gai1'} | {f'nf{i:02d}' for i in range(1, 25)}

PERSIAN_LETTER = re.compile(r'[\u0621-\u064A\u067E\u0686\u0698\u06A9\u06AF\u06CC\u0622]')
LATIN_WORD = re.compile(r"[A-Za-z][A-Za-z0-9.+\-']*")
HARAKAT = re.compile(r'[\u064B-\u0652\u0670]')
ARABIC_FIX = str.maketrans({'ي': 'ی', 'ى': 'ی', 'ك': 'ک'})


def senses_hash(senses: list[dict]) -> str:
    key = json.dumps([s['gloss'] for s in senses], ensure_ascii=False, separators=(',', ':'))
    return hashlib.sha1(key.encode('utf-8')).hexdigest()[:12]


def read_jsonl(path: str) -> list[dict]:
    op = gzip.open if path.endswith('.gz') else open
    with op(path, 'rt', encoding='utf-8') as f:
        return [json.loads(line) for line in f if line.strip()]


def write_jsonl(path: str, rows) -> None:
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    text = ''.join(json.dumps(r, ensure_ascii=False, separators=(',', ':')) + '\n' for r in rows).encode('utf-8')
    if path.endswith('.gz'):
        # mtime 0 and no file name in the header: the same rows always give the same bytes (same sha256)
        with open(path, 'wb') as raw, gzip.GzipFile(filename='', mode='wb', fileobj=raw, mtime=0, compresslevel=9) as f:
            f.write(text)
    else:
        with open(path, 'wb') as f:
            f.write(text)


def clean_fa(s: str) -> str:
    s = s.translate(ARABIC_FIX)
    s = HARAKAT.sub('', s).replace('\u0640', '')
    s = re.sub(r'\s+', ' ', s).strip()
    s = re.sub(r'^(?:\d+[.)]\s+|[-–—•*]\s*)', '', s)
    s = re.sub(r'\s*[;؛]\s*', '، ', s)
    s = re.sub(r'\s*,\s*(?=[\u0600-\u06FF])', '، ', s)
    s = s.replace(' \u200c', ' ').replace('\u200c ', ' ')
    return s.strip(' .،؛;,:')


def line_problem(fa: str, gloss: list[str]) -> str | None:
    """Why one Persian sense line is not acceptable (None = fine). Mirrors backend/src/dict_batch.ts."""
    if not fa:
        return 'empty'
    en = ' '.join(gloss).lower()
    words = LATIN_WORD.findall(fa)
    if not PERSIAN_LETTER.search(fa):
        if words and all(w.lower() in en for w in words):
            return None
        return 'no_persian'
    for w in words:
        if w.lower() not in en:
            return f'latin:{w}'
    if len(fa) > 400:
        return 'too_long'
    return None


def validate(entry: dict, fa: list) -> str | None:
    """None when `fa` is a valid translation of `entry` (one non-empty Persian line per sense)."""
    if not isinstance(fa, list) or not all(isinstance(x, str) for x in fa):
        return 'not_a_list'
    if len(fa) != len(entry['s']):
        return f'senses {len(fa)}/{len(entry["s"])}'
    for line, s in zip(fa, entry['s']):
        p = line_problem(line, s['gloss'])
        if p:
            return p
    return None


# Persian search normalisation, identical to the app's normalizePersian (lib/features/dictionary/user_store.dart):
# Arabic ي/ى/ك -> ی/ک, harakat U+064B-065F/U+0670 and tatweel removed, ZWNJ/ZWJ/LRM/RLM -> space, spaces collapsed.
SEARCH_DROP = re.compile('[\u064B-\u065F\u0670\u0640]')
SEARCH_SPACE = re.compile('[\u200c\u200d\u200f\u200e]')


def normalize_search(s: str) -> str:
    s = s.translate(ARABIC_FIX)
    s = SEARCH_DROP.sub('', s)
    s = SEARCH_SPACE.sub(' ', s)
    return re.sub(r'\s+', ' ', s).strip()
