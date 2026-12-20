#!/usr/bin/env python3
"""Generate data/kanji_fa.json: Persian meanings for kanji, translated by Gemini from KANJIDIC2 English.

This is a maintenance script run by a developer, NOT in CI. CI only reads the committed
data/kanji_fa.json (see build_dict.py), so app builds never call Gemini.

    python3 data/gen_kanji_fa.py --db dict.sqlite                     # graded + frequency-ranked kanji
    python3 data/gen_kanji_fa.py --db dict.sqlite --all               # every KANJIDIC2 kanji with an English meaning
    python3 data/gen_kanji_fa.py --db dict.sqlite --all --max-calls 10  # budget cap per run

The input is the built dictionary (data/build_assets.sh, or gunzip app/assets/db/dict.sqlite.gz).
Every English KANJIDIC sense gets one Persian equivalent, in KANJIDIC's order (most common first); only
"radical (no. N)" senses are skipped. Kanji already in kanji_fa.json are kept, so the script is resumable;
--redo re-requests kanji whose entry has fewer Persian meanings than English senses (e.g. entries from the
old 1-4 meaning version). Each request carries ~60 kanji (--batch) and asks for JSON output; the result is
validated (every kanji back, one Persian string per English sense) and failed kanji are retried in a
later batch. The script stops on a daily-quota 429 and prints how many kanji are left.

Kanji in HAND_FIXED are never overwritten (hand-corrected after review).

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

For EACH kanji below, the English meanings are numbered senses separated by ";". Give exactly ONE short Persian equivalent (a word or a short phrase) for EACH English sense, in the SAME order, so "fa" has exactly as many items as there are English senses.
Rules:
- Translate ONLY the English meanings given for that kanji. Never add a sense that is not in the English list, never skip one, never reorder. The readings are given only to help you pick the right sense of an ambiguous English word (e.g. "bank" of a river vs. a money bank, "line" as a row); do not translate the readings.
- If two English senses are near-synonyms, still give each its own Persian word (a different synonym if possible).
- Use natural, standard modern Persian dictionary style: no articles, no explanations, no parentheses, no English, no transliteration, no punctuation at the end.
- Correct Persian orthography: Persian ی and ک (never Arabic ي or ك), use zero-width non-joiner (U+200C) where standard (e.g. می‌شود, کتاب‌ها, نیم‌روز), no diacritics.
- Counters: render \"counter for X\" as \"شمارندهٔ X\".
- Proper nouns or special uses (e.g. "Japan", "counter for flat things", "radical number 8", "Ph.D.") should be rendered faithfully in Persian (e.g. "ژاپن", "شمارندهٔ اشیای تخت", "دکترا").
- Output one object per kanji, in the same order, with "k" exactly the kanji character as given.

Kanji (kanji | number of senses | English senses | on'yomi | kun'yomi):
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
        if m and PERSIAN_RE.search(m) and not LATIN_RE.search(m) and len(m) <= 60 and m not in out:
            out.append(m)
    return out or None




HAND_FIXED = set('申処幅半電')  # plus 禾 舛 (radical-only in KANJIDIC2, never requested)
def senses(en: str) -> list[str]:
    """KANJIDIC English senses without the 'radical (no. N)' / 'X radical variant' ones (metadata, not
    meanings for learners), nor the '(kokuji)' marker. 'radical (chem)' is a real meaning and is kept."""
    return [m for m in en.split('; ')
            if m.strip() and m.strip() != '(kokuji)' and ('radical' not in m.lower() or 'chem' in m.lower())]


def strip_radical(en: str) -> str:
    return '; '.join(senses(en))


def save(have, path):
    # one kanji per line: small, readable diffs
    with open(path, 'w', encoding='utf-8') as f:
        f.write('{\n' + ',\n'.join(f'{json.dumps(k, ensure_ascii=False)}: {json.dumps(v, ensure_ascii=False)}'
                                    for k, v in sorted(have.items())) + '\n}\n')


def call(batch, timeout=120):
    lines = '\n'.join(f"{k} | {len(senses(en))} | {strip_radical(en)} | {on or '-'} | {kun or '-'}"
                      for k, en, on, kun in batch)
    body = {
        'contents': [{'role': 'user', 'parts': [{'text': PROMPT + lines}]}],
        'generationConfig': {
            'temperature': 0.2,
            'maxOutputTokens': 32768,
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
    ap.add_argument('--all', action='store_true', help='every kanji, not only graded / frequency-ranked ones')
    ap.add_argument('--redo', action='store_true', help='re-request entries with fewer Persian than English senses')
    ap.add_argument('--batch', type=int, default=60)
    ap.add_argument('--max-calls', type=int, default=60)
    ap.add_argument('--out', default=OUT)
    a = ap.parse_args()

    db = sqlite3.connect(a.db)
    where = "meanings <> ''" + ('' if a.all else ' AND (grade IS NOT NULL OR freq IS NOT NULL OR jlpt IS NOT NULL)')
    rows = db.execute(f'SELECT literal, meanings, onyomi, kunyomi FROM kanji WHERE {where} '
                      'ORDER BY (grade IS NULL AND freq IS NULL AND jlpt IS NULL), freq IS NULL, freq, '
                      'jlpt DESC, grade, literal').fetchall()
    rows = [r for r in rows if senses(r[1])]   # only 'radical (no. N)' senses: nothing to translate
    nsense = {r[0]: len(senses(r[1])) for r in rows}
    have = json.load(open(a.out, encoding='utf-8')) if os.path.exists(a.out) else {}

    def done(k):
        if k not in have:
            return False
        return k in HAND_FIXED or not a.redo or len(have[k]) >= min(nsense[k], max(1, nsense[k] - 2))
    todo = [r for r in rows if not done(r[0])]
    print(f'{len(rows)} kanji, {len(rows) - len(todo)} complete, {len(todo)} to request', file=sys.stderr)

    calls = 0
    attempts: dict[str, int] = {}
    redone: set[str] = set()
    quota = False
    while todo and calls < a.max_calls:
        batch, todo = todo[:a.batch], todo[a.batch:]
        calls += 1
        try:
            res = call(batch)
        except urllib.error.HTTPError as e:
            msg = e.read().decode(errors='replace')[:400]
            print(f'call {calls}: HTTP {e.code} {msg}', file=sys.stderr)
            todo = batch + todo
            if e.code == 429:
                if 'PerDay' in msg or 'per day' in msg.lower() or 'daily' in msg.lower():
                    quota = True
                    break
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
            if isinstance(item, dict) and isinstance(item.get('k'), str) and isinstance(item.get('fa'), list):
                k = item['k'].strip()
                n = nsense.get(k)
                # one Persian item per English sense (allow one merged/split sense on long lists)
                if n and (len(item['fa']) == n or (n >= 4 and abs(len(item['fa']) - n) <= 1)):
                    v = valid(item['fa'])
                    if v and len(v) >= max(1, n - 3):
                        got[k] = v
        missing = []
        for r in batch:
            if r[0] in got:
                if r[0] not in HAND_FIXED:
                    have[r[0]] = got[r[0]]
                    redone.add(r[0])
            else:
                attempts[r[0]] = attempts.get(r[0], 0) + 1
                if attempts[r[0]] < 3:
                    missing.append(r)
        todo = todo + missing   # retry failed ones in a later batch
        print(f'call {calls}: {len(batch) - len(missing)}/{len(batch)} ok, total {len(have)}, left {len(todo)}',
              file=sys.stderr)
        save(have, a.out)   # after every call
        time.sleep(4)  # stay well under the RPM limit
    left = [r[0] for r in rows if not done(r[0])]
    print(json.dumps({'calls': calls, 'written': len(redone), 'entries': len(have), 'left': len(left),
                      'daily_quota_hit': quota}))


if __name__ == '__main__':
    main()
