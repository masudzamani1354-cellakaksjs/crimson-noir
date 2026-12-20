#!/usr/bin/env python3
"""Generate data/kanji_fa.json: short Persian meanings for kanji, translated by Gemini from KANJIDIC2 English.

This is a one-off/maintenance script run by a developer, NOT in CI. CI only reads the committed
data/kanji_fa.json (see build_dict.py), so app builds never call Gemini.

    python3 data/gen_kanji_fa.py --db /path/to/dict.sqlite            # all JLPT kanji (N5..N1)
    python3 data/gen_kanji_fa.py --db dict.sqlite --all               # every kanji in KANJIDIC2 (many calls)
    python3 data/gen_kanji_fa.py --db dict.sqlite --max-calls 10      # budget cap

The input is the built dictionary (data/build_assets.sh, or gunzip app/assets/db/dict.sqlite.gz).
Existing entries in kanji_fa.json are kept; only missing kanji are requested, so the script can be
re-run after a partial run or after new kanji are added. Each request carries ~60 kanji and asks for
JSON output; the result is validated (every kanji back, 1-4 non-empty Persian strings) and missing
kanji are retried in a later batch.

API key: sent as header x-goog-api-key from env GEMINI_API_KEY (never printed). HTTPS_PROXY is honoured
by urllib.
"""
import argparse
import json
import os
import re
import sqlite3
import sys
import time
import urllib.error
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, 'kanji_fa.json')
MODEL = 'gemini-3.1-flash-lite'
URL = f'https://generativelanguage.googleapis.com/v1beta/models/{MODEL}:generateContent'

PROMPT = """You translate KANJIDIC2 English kanji meanings into Persian (Farsi) for a Japanese-learning dictionary used by Iranian learners.

For EACH kanji below, give 1 to 4 short Persian meanings (one word or a short phrase each).
Rules:
- Translate ONLY the English meanings given for that kanji. Never add a sense that is not in the English list. The readings are given only to help you pick the right sense of an ambiguous English word; do not translate the readings.
- Put the most central meaning first. If there are more than 4 English meanings, merge near-synonyms and keep the main ones; do not drop a clearly distinct central sense.
- Use natural, standard modern Persian dictionary style: no articles, no explanations, no parentheses, no English, no transliteration, no punctuation at the end.
- Correct Persian orthography: Persian ی and ک (never Arabic ي or ك), use zero-width non-joiner (U+200C) where standard (e.g. می‌شود, کتاب‌ها, نیم‌روز), no diacritics.
- Counters: render \"counter for X\" as \"شمارندهٔ X\".
- Proper nouns or special uses (e.g. "Japan", "counter for flat things", "radical number 8", "Ph.D.") should be rendered faithfully in Persian (e.g. "ژاپن", "شمارندهٔ اشیای تخت", "دکترا").
- Output one object per kanji, in the same order, with "k" exactly the kanji character as given.

Kanji (kanji | English meanings | on'yomi | kun'yomi):
"""

SCHEMA = {
    'type': 'ARRAY',
    'items': {
        'type': 'OBJECT',
        'properties': {
            'k': {'type': 'STRING'},
            'fa': {'type': 'ARRAY', 'items': {'type': 'STRING'}},
        },
        'required': ['k', 'fa'],
    },
}

ARABIC_FIX = str.maketrans({'ي': 'ی', 'ك': 'ک', 'ى': 'ی'})
PERSIAN_RE = re.compile(r'[\u0600-\u06FF]')
LATIN_RE = re.compile(r'[A-Za-z]')


def clean(s: str) -> str:
    s = s.translate(ARABIC_FIX)
    s = re.sub(r'[\u064B-\u0652]', '', s)       # harakat
    s = re.sub(r'\s+', ' ', s).strip(' .،؛;,:')
    s = s.replace(' \u200c', '\u200c').replace('\u200c ', '\u200c')
    return s


def valid(meanings) -> list[str] | None:
    if not isinstance(meanings, list):
        return None
    out = []
    for m in meanings:
        if not isinstance(m, str):
            continue
        m = clean(m)
        if m and PERSIAN_RE.search(m) and not LATIN_RE.search(m) and len(m) <= 40 and m not in out:
            out.append(m)
    return out[:4] or None




def strip_radical(en: str) -> str:
    """Drop KANJIDIC's 'one radical (no.1)'-style senses: metadata, not meanings for learners."""
    kept = [m for m in en.split('; ') if 'radical' not in m.lower()]
    return '; '.join(kept) or en


def save(have, path):
    # one kanji per line: small, readable diffs
    with open(path, 'w', encoding='utf-8') as f:
        f.write('{\n' + ',\n'.join(f'{json.dumps(k, ensure_ascii=False)}: {json.dumps(v, ensure_ascii=False)}'
                                    for k, v in sorted(have.items())) + '\n}\n')


def call(batch, timeout=120):
    lines = '\n'.join(f"{k} | {strip_radical(en)} | {on or '-'} | {kun or '-'}" for k, en, on, kun in batch)
    body = {
        'contents': [{'role': 'user', 'parts': [{'text': PROMPT + lines}]}],
        'generationConfig': {
            'temperature': 0.2,
            'responseMimeType': 'application/json',
            'responseSchema': SCHEMA,
        },
    }
    req = urllib.request.Request(
        URL, data=json.dumps(body, ensure_ascii=False).encode(),
        headers={'Content-Type': 'application/json',
                 'x-goog-api-key': os.environ.get('GEMINI_API_KEY', 'placeholder')})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        d = json.load(r)
    text = ''.join(p.get('text', '') for p in d['candidates'][0]['content']['parts'] if not p.get('thought'))
    return json.loads(text)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--db', required=True)
    ap.add_argument('--all', action='store_true', help='every kanji, not only JLPT ones')
    ap.add_argument('--batch', type=int, default=60)
    ap.add_argument('--max-calls', type=int, default=75)
    ap.add_argument('--out', default=OUT)
    a = ap.parse_args()

    db = sqlite3.connect(a.db)
    where = "meanings <> ''" + ('' if a.all else ' AND jlpt IS NOT NULL')
    rows = db.execute(f'SELECT literal, meanings, onyomi, kunyomi FROM kanji WHERE {where} '
                      'ORDER BY jlpt DESC, freq IS NULL, freq').fetchall()
    have = json.load(open(a.out, encoding='utf-8')) if os.path.exists(a.out) else {}
    todo = [r for r in rows if r[0] not in have]
    print(f'{len(rows)} kanji, {len(have)} already done, {len(todo)} to request', file=sys.stderr)

    calls = 0
    attempts: dict[str, int] = {}
    while todo and calls < a.max_calls:
        batch, todo = todo[:a.batch], todo[a.batch:]
        calls += 1
        try:
            res = call(batch)
        except urllib.error.HTTPError as e:
            msg = e.read().decode(errors='replace')[:300]
            print(f'call {calls}: HTTP {e.code} {msg}', file=sys.stderr)
            todo = batch + todo
            if e.code == 429:
                time.sleep(30)
            elif e.code >= 500:
                time.sleep(10)
            else:
                break
            continue
        except Exception as e:  # timeout, bad JSON
            print(f'call {calls}: {type(e).__name__}: {e}', file=sys.stderr)
            todo = batch + todo
            time.sleep(5)
            continue
        got = {}
        for item in res if isinstance(res, list) else []:
            if isinstance(item, dict) and isinstance(item.get('k'), str):
                v = valid(item.get('fa'))
                if v:
                    got[item['k'].strip()] = v
        missing = []
        for r in batch:
            if r[0] in got:
                have[r[0]] = got[r[0]]
            else:
                attempts[r[0]] = attempts.get(r[0], 0) + 1
                if attempts[r[0]] < 4:
                    missing.append(r)
        todo = todo + missing   # retry missing ones in a later batch
        print(f'call {calls}: {len(batch) - len(missing)}/{len(batch)} ok, total {len(have)}, left {len(todo)}',
              file=sys.stderr)
        save(have, a.out)   # after every call
        time.sleep(4)  # stay well under the RPM limit
    print(json.dumps({'calls': calls, 'done': len(have), 'left': len(todo)}))


if __name__ == '__main__':
    main()
