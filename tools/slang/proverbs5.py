#!/usr/bin/env python3
"""proverbs-5: many more Persian ضرب‌المثل / کنایه for the Japanese side (kinaye-fa, proverb-fa).

Maintenance script (like add_handwritten.py). It reads raw downloads (--raw, see below), writes the committed source
snapshots into data/slang/sources/ and adds rows to data/slang/{kinaye,proverb}_fa.tsv. The build
(build_sections.py) re-checks every headword against those snapshots.

Sources (all text below comes from them; nothing is typed by hand):
  * fa.wikiquote «ضرب‌المثل‌های فارسی» (rev 193139, snapshot already in sources/fa_wikiquote.json),
    «ضرب‌المثل‌های خراسانی» (rev 187694, sources/fa_wikiquote_kh.json), «ضرب‌المثل‌های اصفهانی» (CC BY-SA 4.0).
  * fa.wikisource «هزار و یک سخن در امثال و نصایح و حکم», امیرقلی امینی, 1299 SH — tagged public domain in Iran
    ({{مالکیت عمومی در ایران}}); the proverb list of every page (revision ids recorded).
  * علی‌اکبر دهخدا، «امثال و حکم» (4 vols, first ed. 1308–1311 SH). Dehkhoda died 1334 SH / 1956: Iran's copyright law
    (1348, art. 12) protected economic rights 30 years after death, raised to 50 years on 1389/05/31 — either way the
    work is public domain in Iran (since 1986 / 2006). Text read from the typed edition at ablibrary.net
    (book ids 14677–14680 = vols 1–4), headword + its short explanation + volume/page.
  * fa.wiktionary «کنایه از …» lines (sources/fa_fawikt_lines.json) as explanations.

Rules:
  * the headword is the source's text (Dehkhoda's text with its orthography normalised: Arabic ي/ك → ی/ک, the lost
    half-space restored where the print has a final-form yeh inside a word (مىرود → می‌رود), هء → هٔ). Duplicates are folded by fa_norm (build_sections.py).
  * the Persian meaning (fa_meaning) is the source's own explanation (Dehkhoda / wikiquote / fa.wiktionary), shortened
    to its first sentences, with its reference (fa_meaning_src). No meaning is invented: a row without one ships with
    an empty meaning and the app offers the labelled AI explanation instead.
  * new rows have no Japanese meaning (meaning_src = none), no literal meaning, no example and no Finglish (no source
    gives a transliteration).
  * left out: Arabic sayings (Dehkhoda also lists Arabic proverbs), verse quotations without an explanation in
    Dehkhoda, ethnic / religious slurs.

    python3 tools/slang/proverbs5.py --raw work/proverbs5 [--max-proverb 2000] [--max-kinaye 2000]
--raw holds: raw/fa.wikiquote.org.json (page wikitexts), raw/hezar.json (wikisource Page texts), dk/*.json (Dehkhoda
pages parsed by dk_scrape.py: one file per page with its headings and paragraphs).
"""
from __future__ import annotations

import argparse
import collections
import csv
import glob
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, '..', '..'))
SRC = os.path.join(ROOT, 'data', 'slang')
sys.path.insert(0, HERE)
from build_sections import fa_norm  # noqa: E402

COLS = ['word', 'finglish', 'cat', 'register', 'literal', 'meaning', 'ex_fa', 'ex_ja', 'src', 'equiv', 'meaning_src',
        'fa_meaning', 'fa_meaning_src']
DK_BOOKS = {14677: 1, 14678: 2, 14679: 3, 14680: 4}
FA_DIGITS = str.maketrans('۰۱۲۳۴۵۶۷۸۹', '0123456789')

# ethnic / religious slurs and words that only appear in such sayings (kept out, as in slang-fa)
SLUR_WORDS = ['جهود', 'یهودی', 'ارمنی', 'گبر', 'ترک خر', 'عرب ملخ', 'کافر', 'زرتشتی', 'هندو', 'کولی', 'لر ', 'ترکه', 'عرب',
              'کرد ', 'رشتی', 'قزوینی', 'اصفهانی', 'زنگی', 'سیاه‌زنگی', 'سنی', 'شیعه', 'رافضی', 'مسلمان', 'نصاری', 'ترسا']
VULGAR = ['کون', 'گه', 'گوه', 'ریدن', 'رید', 'ریده', 'کیر', 'جنده', 'گوز', 'گاییدن', 'خایه', 'قحبه', 'کونش', 'کونی']
BODY = ['دست', 'پا', 'سر', 'چشم', 'دل', 'زبان', 'دهان', 'دهن', 'گوش', 'رو', 'دماغ', 'شکم', 'ریش', 'سبیل', 'گردن', 'کمر',
        'پشت', 'لب', 'دندان', 'ناخن', 'مو', 'جگر', 'خون', 'استخوان', 'پوست', 'انگشت', 'شانه', 'بینی', 'ابرو', 'مغز', 'کله']
PERSIAN_WORDS = {'است', 'را', 'که', 'از', 'به', 'با', 'هم', 'چه', 'نه', 'این', 'آن', 'بود', 'شد', 'کرد', 'کند', 'دارد',
                 'ندارد', 'نیست', 'هست', 'تا', 'اگر', 'برای', 'خود', 'هر', 'کس', 'کسی', 'یک', 'دو', 'صد', 'هزار', 'بر',
                 'در', 'خر', 'سگ', 'گربه', 'آب', 'نان', 'خانه', 'کار', 'دیگ', 'زن', 'مرد',
                 'باشد', 'شود', 'گوید', 'گفت', 'آید', 'آمد', 'رود', 'رفت', 'زد', 'زند', 'خورد', 'خورد.', 'بی', 'ز', 'چو'}
ARABIC_MARK = re.compile(r'(^|\s)(ال\S+|فى|على|عن|لا|إن|اذا|إذا|كل|قد|لم|لن|هو|هى|يا)(?=\s|$)')


def clean_wiki(s: str) -> str:
    s = re.sub(r'<ref[^>]*?/>|<ref[^>]*>.*?</ref>', '', s)
    s = re.sub(r'<[^>]+>', '', s)
    s = re.sub(r'\{\{[^{}]*\}\}', '', s)
    s = re.sub(r'\[\[(?:[^|\]]*\|)?([^\]]*)\]\]', r'\1', s)
    s = re.sub(r"'{2,}", '', s)
    return s.strip()


def strip_head(s: str) -> str:
    s = s.strip()
    if s.startswith('«') and '»' in s[1:]:
        s = s[1:s.index('»', 1)]  # «proverb» attribution → proverb
    s = s.strip('«»"“” ')
    s = re.sub(r'\s*\((?:[^()\s]+\s?){1,3}\)\s*[.!]?$', '', s)  # trailing (attribution)
    s = re.sub(r'[\s.!؟?،,؛:]+$', '', s)
    s = s.strip('«»"“” ')
    return re.sub(r'\s+', ' ', s)


def dk_fix(s: str) -> str:
    """Dehkhoda text as printed online → modern orthography (letters only; words unchanged)."""
    s = s.replace('ي', 'ی').replace('ك', 'ک').replace('هء', 'هٔ').replace('ۀ', 'هٔ')
    s = re.sub('ى(?=[\u0600-\u06ff])', 'ی\u200c', s)  # a final-form yeh inside a word = a half-space that was lost
    s = s.replace('ى', 'ی')
    s = re.sub(r'\s+([.،؛:!؟)])', r'\1', s).replace('( ', '(')
    s = re.sub(r'\s+', ' ', s)
    return s.strip()


def is_persian(h: str) -> bool:
    words = h.replace('\u200c', ' ').split()
    if not words:
        return False
    pers = sum(1 for w in words if w in PERSIAN_WORDS or w.startswith(('می', 'نمی', 'بی')) or re.search('[پچژگ]', w))
    arab = len(ARABIC_MARK.findall(h)) + h.count('ة') + len(re.findall('[\u064b-\u064d]', h))
    return pers >= 1 and arab < pers


def is_kinaye(h: str, fa_meaning: str = '') -> bool:
    w = h.replace('\u200c', ' ').split()
    if re.search(r'(^|\s)(است|نیست|باشی|باشد|به که|بهتر|اگر|هر که|هرکه)(\s|$)', h.replace('\u200c', ' ')):
        return False  # a full sentence (a proverb), even when it ends with an infinitive
    last = w[-1] if w else ''
    if len(last) > 2 and re.search(r'(دن|تن)$', last) and last not in ('تن', 'گردن', 'کودن', 'دامن', 'دشمن'):
        return True
    if h.startswith(('مثل ', 'مثال ', 'چون ', 'عین ')) and len(w) <= 6:
        return True
    return fa_meaning.startswith('کنایه')


def has_any(h: str, words: list[str]) -> bool:
    t = ' ' + h.replace('\u200c', ' ') + ' '
    return any((' ' + x.strip() + ' ') in t or (x.endswith(' ') and (' ' + x) in t) for x in words)


def cat_for(kind: str, h: str, src: str) -> tuple[str, str]:
    vulgar = has_any(h, VULGAR)
    if kind == 'proverb':
        if vulgar:
            return 'rude', 'rude'
        if src.startswith(('wqkh', 'wqisf')):
            return 'regional', 'neutral'
        if '/' in h:
            return 'classic', 'neutral'
        return 'everyday', 'neutral'
    if vulgar:
        return 'rude', 'rude'
    if has_any(h, BODY):
        return 'body', 'neutral'
    return 'situation', 'neutral'


# ───────────────────────── sources ─────────────────────────

def first_sentences(t: str, limit: int = 220) -> str:
    t = re.split(r'\s(?:مثال|تمثل|نظیر|رجوع به|اقتباس|حدیث|مثل)\s*:', ' ' + t)[0].strip()
    t = re.split(r'\s(?:رجوع به|نظیر|مثال|تمثل)\b', ' ' + t)[0].strip()
    parts = [p.strip() for p in re.split(r'(?<=[.!؟])\s+', t) if p.strip()]
    out = ''
    for p in parts:
        if len(out) + len(p) > limit and out:
            break
        out = (out + ' ' + p).strip()
    return out[:limit].strip()


def load_dehkhoda(raw: str):
    ents, cur = [], None
    for b, vol in DK_BOOKS.items():
        for fn in sorted(glob.glob(os.path.join(raw, 'dk', f'{b}_*.json'))):
            d = json.load(open(fn, encoding='utf-8'))
            for kind, txt in d['items']:
                if re.fullmatch(r'[٠-٩0-9]+', txt.strip()):
                    continue
                if kind == 'h':
                    cur = dict(h=txt.strip(), vol=vol, page=int(d['printed']) if (d['printed'] or '').isdigit() else None,
                               url=f'https://ablibrary.net/book_content/b/{b}/{d["p"]}', body=[])
                    ents.append(cur)
                elif cur is not None:
                    cur['body'].append((kind, txt))
    # sentences that start very many entries are attributions (poet / book names), not explanations
    starts = collections.Counter()
    for e in ents:
        t = next((x for k, x in e['body'] if k == 't'), '')
        s = re.split(r'\s\.\s|\.$', t.lstrip('. ').strip())[0].strip()
        if s:
            starts[s] += 1
    attrib = {s for s, n in starts.items() if n >= 6}
    out = []
    for e in ents:
        h = strip_head(dk_fix(strip_head(e['h'])))
        if not h or '. . .' in e['h'] or '*' in e['h'] or '…' in e['h'] or len(h) > 90:
            continue
        t = next((x for k, x in e['body'] if k == 't'), '')
        dfn = ''
        raw_t = t.strip()
        if raw_t and not raw_t.startswith(('(', '. . .', '…', '«')):
            body = re.sub(r'«\s*\d+\s*»', '', raw_t).lstrip('. ').strip()
            # a register label first ("بمزاح .", "بطعنه .") is skipped; the explanation follows it
            body = re.sub(r'^(بمزاح|بطعنه|بتمسخر|بكنايه|بتعريض|بتحقير|بشوخى|بسخريه|در تداول عامه)\s*[.،]\s*', '', body)
            first = re.split(r'\s\.\s|\.$', body)[0].strip()
            if first and first not in attrib and not re.match(r'(تمثل|نظیر|رجوع|مثال|اقتباس|حدیث|قرآن|آیه|مثل)\b', dk_fix(first)) \
                    and '. . . )' not in body[:120] and len(first.split()) >= 2:
                dfn = first_sentences(dk_fix(body))
                if len(dfn.split()) <= 8 and re.search(r'رساله|دیوان|تاریخ|کتاب|خواجه|شیخ|مولوی|سعدی|حافظ|نظامی|فردوسی|جامی|ناصرخسرو|ناصر خسرو|سنایی|عطار|انوری|خاقانی|اوحدی|منوچهری|مجمع الامثال|جامع التمثیل|نامه', dfn):
                    dfn = ''
                if not re.search(r'[\u0600-\u06ff]{2,}\S*\s+\S*[\u0600-\u06ff]{2,}', dfn):
                    dfn = ''  # not a sentence (a stray mark or a single word)
                if re.search(r'(^|\s)(لر|لری|ترک|ترکی|عرب|عربی|جهود|یهودی|کرد|کردی|گبر|ارمنی|هندو|زنگی)(\s|$|[.،])', dfn):
                    dfn = ''  # anecdotes about an ethnic or religious group are left out (no slurs)
                if dfn.endswith(':') or re.match(r'(از |جامع التمثیل|قابوسنامه|مرزبان|گلستان|بوستان|کلیله|تاریخ |دیوان )', dfn):
                    dfn = ''
        out.append(dict(h=h, def_=dfn, vol=e['vol'], page=e['page'], url=e['url']))
    return out


def load_wikiquote(raw: str):
    d = json.load(open(os.path.join(raw, 'raw', 'fa.wikiquote.org.json'), encoding='utf-8'))
    rows = []
    p = d['ضرب‌المثل‌های فارسی']
    lines = p['text'].split('\n')
    started = False
    for i, l in enumerate(lines):
        if l.startswith('== آ'):
            started = True
        if not started or not l.startswith('* '):
            continue
        h = strip_head(clean_wiki(l[2:]))
        if not h or len(h) > 120:
            continue
        expl = ''
        j = i + 1
        while j < len(lines) and lines[j].startswith('**'):
            x = clean_wiki(lines[j].lstrip('*: '))
            if x and not expl:
                expl = x
            j += 1
        rows.append(dict(h=h, expl=expl, src='wq'))
    for l in lines:
        m = re.match(r"\|\s*caption\d+\s*=\s*(.*)", l)
        if m and '~' in m.group(1):
            h, ex = m.group(1).split('~', 1)
            h = strip_head(clean_wiki(h))
            if h:
                rows.append(dict(h=h, expl=clean_wiki(ex).strip(), src='wq'))
    isf = d.get('ضرب‌المثل‌های اصفهانی')
    isf_lines = []
    if isf:
        sec = ''
        for l in isf['text'].split('\n'):
            if l.startswith('=='):
                sec = l
                continue
            if 'ضرب' in sec and re.match(r'^\*[^*]', l):
                h = strip_head(clean_wiki(l[1:]))
                if h and not h.startswith('http'):
                    rows.append(dict(h=h, expl='', src='wqisf'))
                    isf_lines.append(h)
    kh = json.load(open(os.path.join(SRC, 'sources', 'fa_wikiquote_kh.json'), encoding='utf-8'))
    for l in kh['lines'][3:]:
        x = clean_wiki(l.lstrip('* '))
        m = re.match(r'^([^()،]+?)\s*\(([^)]*)\)\s*(?:[،,]\s*(.*))?$', x)
        if not m:
            continue
        h = strip_head(m.group(1))
        expl = (m.group(3) or '').strip()
        if h and len(h.split()) >= 2:
            rows.append(dict(h=h, expl=expl if expl.startswith('کنایه') or len(expl) > 8 else '', src='wqkh'))
    return rows, dict(isf=dict(title='ضرب‌المثل‌های اصفهانی', url='https://fa.wikiquote.org/wiki/%D8%B6%D8%B1%D8%A8%E2%80%8C%D8%A7%D9%84%D9%85%D8%AB%D9%84%E2%80%8C%D9%87%D8%A7%DB%8C_%D8%A7%D8%B5%D9%81%D9%87%D8%A7%D9%86%DB%8C',
                                       revid=isf['revid'] if isf else None, license='CC BY-SA 4.0', lines=isf_lines))


def load_hezar(raw: str):
    d = json.load(open(os.path.join(raw, 'raw', 'hezar.json'), encoding='utf-8'))
    out, pages = [], {}
    for title, p in d.items():
        n = int(title.split('/')[-1].translate(FA_DIGITS))
        for l in p['text'].split('\n'):
            if not l.startswith('#'):
                continue
            x = re.sub(r'<li[^>]*>|</li>', '', l.lstrip('# '))
            x = re.sub(r'\(\{\{نکته\|[^}]*\}\}\)', '', x)
            h = strip_head(clean_wiki(x))
            if h and len(h.split()) >= 2:
                out.append(dict(h=h, page=n, src='hezar'))
                pages.setdefault(str(n), {'revid': p['revid'], 'lines': []})['lines'].append(h)
    return out, pages


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument('--raw', required=True)
    ap.add_argument('--max-proverb', type=int, default=2000)
    ap.add_argument('--max-kinaye', type=int, default=2000)
    a = ap.parse_args()

    dk = load_dehkhoda(a.raw)
    dk_by = {}
    for e in dk:
        k = fa_norm(e['h'])
        if len(k) >= 4 and (k not in dk_by or (not dk_by[k]['def_'] and e['def_'])):
            dk_by[k] = e
    import difflib
    buckets = collections.defaultdict(list)
    for k in dk_by:
        buckets[k[:3]].append(k)

    def dk_match(h: str):
        k = fa_norm(h)
        if k in dk_by:
            return dk_by[k]
        best, br = None, 0.0
        for c in buckets.get(k[:3], ()):
            if abs(len(c) - len(k)) > max(4, len(k) // 5):
                continue
            r = difflib.SequenceMatcher(None, k, c).ratio()
            if r > br:
                best, br = c, r
        return dk_by[best] if best and br >= 0.88 else None
    wq, extra = load_wikiquote(a.raw)
    hz, hz_pages = load_hezar(a.raw)
    fawl = json.load(open(os.path.join(SRC, 'sources', 'fa_fawikt_lines.json'), encoding='utf-8'))
    fawikt_def = {}
    for title, page in fawl.items():
        for l in page['lines']:
            m = re.search(r'کنایه از\s+([^.«]+)', l)
            if m:
                fawikt_def.setdefault(fa_norm(title), (clean_wiki('کنایه از ' + m.group(1)).strip(), title, page['revid']))

    def has_slur(h: str) -> bool:
        return has_any(h, SLUR_WORDS)

    # existing rows (kept as they are; a Persian meaning from a source is added when one exists)
    existing = {}
    for kind in ('kinaye', 'proverb'):
        with open(os.path.join(SRC, f'{kind}_fa.tsv'), encoding='utf-8', newline='') as f:
            rows = list(csv.DictReader(f, delimiter='\t', quoting=csv.QUOTE_NONE, escapechar='\\'))
        existing[kind] = rows
    seen = {fa_norm(r['word']) for k in existing for r in existing[k]}

    used_dk = {}

    def fa_meaning_for(h: str, expl: str = '', src_hint: str = '') -> tuple[str, str]:
        k = fa_norm(h)
        if expl and len(expl) > 6 and re.search('[\u0600-\u06ff]', expl):
            return first_sentences(expl), src_hint
        if k in fawikt_def:
            t, title, rev = fawikt_def[k]
            return t, f'fawikt:{title}'
        e = dk_match(h)
        if e and e['def_']:
            used_dk[fa_norm(e['h'])] = e
            return e['def_'], f'dk:{e["vol"]}:{e["page"]}'
        return '', ''

    # 1) meanings for existing rows
    for kind, rows in existing.items():
        for r in rows:
            r.setdefault('fa_meaning', '')
            r.setdefault('fa_meaning_src', '')
            if not r.get('fa_meaning'):
                m, s = fa_meaning_for(r['word'])
                r['fa_meaning'], r['fa_meaning_src'] = m, s

    # 2) candidates in priority order: wikiquote (common usage) → Amini → Dehkhoda (only with an explanation)
    new = {'kinaye': [], 'proverb': []}

    def add(h: str, src: str, expl: str = '', expl_src: str = '') -> None:
        h = strip_head(h)
        k = fa_norm(h)
        if len(k) < 5 or k in seen or has_slur(h) or not is_persian(h) or len(h) > 110:
            return
        seen.add(k)
        m, ms = fa_meaning_for(h, expl, expl_src)
        e = dk_match(h)
        srcs = [src]
        if e and not src.startswith('dk'):
            srcs.append(f'dk:{e["vol"]}:{e["page"]}')
            used_dk[fa_norm(e['h'])] = e
        kind = 'kinaye' if is_kinaye(h, m) else 'proverb'
        cat, reg = cat_for(kind, h, src)
        new[kind].append({'word': h, 'finglish': '', 'cat': cat, 'register': reg, 'literal': '', 'meaning': '',
                          'ex_fa': '', 'ex_ja': '', 'src': '+'.join(srcs), 'equiv': '', 'meaning_src': 'none',
                          'fa_meaning': m, 'fa_meaning_src': ms})

    for r in wq:
        add(r['h'], r['src'], r['expl'], r['src'])
    hz_dk = [r for r in hz if dk_match(r['h'])]
    hz_rest = [r for r in hz if not dk_match(r['h'])]
    for r in hz_dk:
        add(r['h'], f'hezar:{r["page"]}')
    dk_only = [e for e in dk if e['def_']]
    for e in dk_only:
        k = fa_norm(e['h'])
        if len(new['proverb']) + len(existing['proverb']) >= a.max_proverb and len(new['kinaye']) + len(existing['kinaye']) >= a.max_kinaye:
            break
        kind = 'kinaye' if is_kinaye(e['h'], e['def_']) else 'proverb'
        cap = a.max_kinaye if kind == 'kinaye' else a.max_proverb
        if len(new[kind]) + len(existing[kind]) >= cap:
            continue
        dk_by.setdefault(k, e)
        add(e['h'], f'dk:{e["vol"]}:{e["page"]}')
    for r in hz_rest:
        if len(new['proverb']) + len(existing['proverb']) >= a.max_proverb:
            break
        add(r['h'], f'hezar:{r["page"]}')

    # write TSVs (old rows first, unchanged order; new rows after)
    for kind in ('kinaye', 'proverb'):
        rows = existing[kind] + new[kind]
        with open(os.path.join(SRC, f'{kind}_fa.tsv'), 'w', encoding='utf-8', newline='') as f:
            w = csv.DictWriter(f, fieldnames=COLS, delimiter='\t', quoting=csv.QUOTE_NONE, escapechar='\\', lineterminator='\n')
            w.writeheader()
            for r in rows:
                w.writerow({c: (r.get(c) or '').replace('\t', ' ').replace('\n', ' ') for c in COLS})
    # source snapshots
    dk_snap = {'title': 'امثال و حکم — علی‌اکبر دهخدا (۱۲۵۸–۱۳۳۴ ش)', 'url': 'https://ablibrary.net/books/14677',
               'license': 'public domain in Iran (author died 1334 SH / 1956; law of 1348 art. 12: 30 years, 50 years since 1389)',
               'volumes': {str(v): f'https://ablibrary.net/book_content/b/{b}/1' for b, v in DK_BOOKS.items()},
               'entries': {}}
    keep = {}
    for e in used_dk.values():
        keep[(e['vol'], e['page'], e['h'], e['def_'])] = e
    for kind in new:
        for r in new[kind]:
            for s in r['src'].split('+'):
                if s.startswith('dk:'):
                    _, vol, page = s.split(':')
                    for e in dk:  # the entry on that page (the one the row was taken from or matched to)
                        if e['vol'] == int(vol) and e['page'] == int(page) and (fa_norm(e['h']) == fa_norm(r['word']) or e is dk_match(r['word'])):
                            keep[(e['vol'], e['page'], e['h'], e['def_'])] = e
    dk_snap['entries'] = [{'h': e['h'], 'def': e['def_'], 'vol': e['vol'], 'page': e['page'], 'url': e['url']}
                          for _, e in sorted(keep.items(), key=lambda kv: (kv[0][0], kv[0][1] or 0, kv[0][2]))]
    json.dump(dk_snap, open(os.path.join(SRC, 'sources', 'fa_dehkhoda_amsal.json'), 'w', encoding='utf-8'), ensure_ascii=False, indent=0)
    json.dump({'title': 'هزار و یک سخن در امثال و نصایح و حکم — امیرقلی امینی (۱۲۹۹ ش)',
               'url': 'https://fa.wikisource.org/wiki/%D9%87%D8%B2%D8%A7%D8%B1_%D9%88_%DB%8C%DA%A9_%D8%B3%D8%AE%D9%86',
               'license': 'public domain in Iran ({{مالکیت عمومی در ایران}} on fa.wikisource)', 'index': 'HezaroYekSokhan.pdf',
               'pages': hz_pages}, open(os.path.join(SRC, 'sources', 'fa_hezar_sokhan.json'), 'w', encoding='utf-8'), ensure_ascii=False, indent=0)
    json.dump(extra['isf'], open(os.path.join(SRC, 'sources', 'fa_wikiquote_isf.json'), 'w', encoding='utf-8'), ensure_ascii=False, indent=0)
    rep = {k: dict(existing=len(existing[k]), new=len(new[k]), total=len(existing[k]) + len(new[k]),
                   fa_meaning=sum(1 for r in existing[k] + new[k] if r.get('fa_meaning')),
                   ja_meaning=sum(1 for r in existing[k] + new[k] if r.get('meaning')),
                   by_src=collections.Counter(r['src'].split('+')[0].split(':')[0] for r in new[k]))
           for k in new}
    print(json.dumps(rep, ensure_ascii=False, indent=1, default=dict))


if __name__ == '__main__':
    main()
