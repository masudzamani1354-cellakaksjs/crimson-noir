"""«کنایه» (idioms / indirect expressions) and «ضرب‌المثل» (proverbs) packs, both directions.

Called from build_slang.py (same cache, same Rubifier, same rules). Inputs (all committed):
  data/slang/kinaye_ja.tsv   seq sense head cat register literal meaning ex_ja ex_fa ex_src equiv
  data/slang/proverb_ja.tsv  (same columns)   Japanese 慣用句 / 婉曲表現 / ことわざ / 四字熟語 for Persian speakers.
                              head = a form of JMdict entry <seq>; literal/meaning/ex_fa in Persian.
                              equiv = a Persian proverb or idiom that really exists in the sources (it must be found in
                              the fa.wikiquote snapshot or be an en.wiktionary Persian idiom/proverb page), '-' = there
                              is no real equivalent, '' = not given.
  data/slang/kinaye_fa.tsv   word finglish cat register literal meaning ex_fa ex_ja src equiv
  data/slang/proverb_fa.tsv  (same columns)   Persian کنایه / ضرب‌المثل for Japanese learners. word must be found in
                              its source: src = wq (fa.wikiquote «ضرب‌المثل‌های فارسی» snapshot; the word must be
                              contained in one of its lines), enwikt (an en.wiktionary page in a Persian
                              idiom/proverb/colloquial category) or fawikt (a fa.wiktionary page). literal/meaning/ex_ja
                              in Japanese. equiv = jm:<seq> (a JMdict entry that JMdict itself tags as an idiom,
                              proverb or yojijukugo, or that is listed in a ja/en Wiktionary idiom/proverb category),
                              '-' = no real equivalent, '' = not given.
Nothing is guessed: Japanese readings come from JMdict (+ JmdictFurigana check, same as slang), Japanese text gets
verified furigana only, and an entry whose headword is not in its source stops the build.
"""
from __future__ import annotations

import os
import re
import json

KINAYE_JA_CATS = [
    ('body', 'با اعضای بدن (دست، چشم، دل…)', '体の慣用句'),
    ('animal', 'با حیوان‌ها', '動物の慣用句'),
    ('feeling', 'حس و حال', '気持ち'),
    ('people', 'آدم‌ها و رفتار', '人・行動'),
    ('situation', 'وضع و موقعیت', '状況'),
    ('euph', 'غیرمستقیم و مؤدبانه (مرگ، دستشویی…)', '婉曲表現'),
    ('adult', 'غیرمستقیم جنسی (بزرگسال)', '性的な婉曲（成人）'),
]
PROVERB_JA_CATS = [
    ('kotowaza', 'ضرب‌المثل (ことわざ)', 'ことわざ'),
    ('yoji', 'چهارکانجی (四字熟語)', '四字熟語'),
]
KINAYE_FA_CATS = [
    ('body', 'با اعضای بدن', '体を使った表現'),
    ('people', 'آدم‌ها و رفتار', '人・行動'),
    ('situation', 'وضع و موقعیت', '状況'),
    ('feeling', 'حس و حال', '気持ち'),
    ('euph', 'غیرمستقیم و مؤدبانه', '婉曲表現'),
    ('rude', 'بی‌ادبانه و رکیک', '下品・失礼'),
]
PROVERB_FA_CATS = [
    ('everyday', 'مثل‌های روزمره', '日常のことわざ'),
    ('classic', 'از شعر و ادب', '古典・詩から'),
    ('regional', 'محلی (خراسانی و…)', '地方のことわざ（ホラーサーンなど）'),
    ('rude', 'مثل‌های رکیک', '下品なことわざ'),
]
ADULT_CATS = {'adult'}

_FA_NORM = [(re.compile('[\u064A\u0649]'), '\u06CC'), (re.compile('\u0643'), '\u06A9'),
            (re.compile('[\u064B-\u065F\u0670\u0640]'), ''), (re.compile('[\u0623\u0625]'), '\u0627')]


def fa_norm(s: str) -> str:
    for r, b in _FA_NORM:
        s = r.sub(b, s)
    s = s.replace('\u0622', 'ا').replace('ۀ', 'ه').replace('ة', 'ه').replace('ئ', 'ی')
    return re.sub(r'[\s\u200c\u200d\u200e\u200f«»"\'.,،؛:!?؟()\[\]/\-–—…]+', '', s)


class FaSources:
    def __init__(self, src_dir: str):
        wq = json.load(open(os.path.join(src_dir, 'fa_wikiquote.json'), encoding='utf-8'))
        self.wq = wq
        self.wq_norm = [fa_norm(x) for x in wq['lines']]
        p = os.path.join(src_dir, 'fa_wikiquote_more.json')
        self.wqm = json.load(open(p, encoding='utf-8')) if os.path.exists(p) else {'lines': []}
        self.wqm_norm = [fa_norm(x) for x in self.wqm['lines']]
        self.enwk = json.load(open(os.path.join(src_dir, 'fa_wiktionary.json'), encoding='utf-8'))
        self.fawk = json.load(open(os.path.join(src_dir, 'fa_fawiktionary.json'), encoding='utf-8'))
        self.enwk_norm = {fa_norm(k): k for k in self.enwk}
        p = os.path.join(src_dir, 'fa_fawikt_lines.json')
        self.fawl = json.load(open(p, encoding='utf-8')) if os.path.exists(p) else {}
        p = os.path.join(src_dir, 'fa_wikiquote_kh.json')
        self.wqkh = json.load(open(p, encoding='utf-8')) if os.path.exists(p) else {'lines': []}
        self.wqkh_norm = [fa_norm(x) for x in self.wqkh['lines']]

    def wq_line(self, word: str) -> int | None:
        n = fa_norm(word)
        if len(n) < 4:
            return None
        for i, x in enumerate(self.wq_norm):
            if n in x:
                return i
        return None

    def exists(self, text: str) -> str | None:
        """Where a Persian proverb/idiom used as an equivalent is attested (None = nowhere)."""
        if self.wq_line(text) is not None:
            return 'wq'
        k = self.enwk_norm.get(fa_norm(text))
        if k and set(self.enwk[k]['cats']) & {'idioms', 'proverbs', 'colloquial', 'slang', 'informal', 'euphemisms'}:
            return 'enwikt'
        n = fa_norm(text)
        if len(n) >= 4 and any(n in x for x in self.wqm_norm):
            return 'wq'
        for title, page in self.fawl.items():
            if n == fa_norm(title) or any(n in fa_norm(v) for l in page['lines'] for v in (l, l.replace('~', title))):
                return 'fawikt'
        return None

    def source(self, word: str, src: str) -> dict | None:
        if src == 'wq':
            i = self.wq_line(word)
            if i is None:
                n = fa_norm(word)
                if len(n) >= 4 and any(n in x for x in self.wqm_norm):
                    return dict(name='ویکی‌گفتاورد: ضرب‌المثل‌های فارسی', url=self.wqm['url'],
                                ref=f'revision {self.wqm["revid"]}', license='CC BY-SA 4.0')
                return None
            return dict(name='ویکی‌گفتاورد: ضرب‌المثل‌های فارسی', url=self.wq['url'],
                        ref=f'revision {self.wq["revid"]}', license='CC BY-SA 4.0')
        if src == 'enwikt':
            if word not in self.enwk:
                return None
            return dict(name='English Wiktionary', url=f'https://en.wiktionary.org/wiki/{word.replace(" ", "_")}#Persian',
                        license='CC BY-SA 4.0')
        if src == 'wqkh':
            n = fa_norm(word)
            if len(n) < 4 or not any(n in x for x in self.wqkh_norm):
                return None
            return dict(name='ویکی‌گفتاورد: ضرب‌المثل‌های خراسانی', url=self.wqkh['url'],
                        ref=f'revision {self.wqkh.get("revid", "")}', license='CC BY-SA 4.0')
        if src.startswith('fawikt:'):
            title = src.split(':', 1)[1]
            page = self.fawl.get(title)
            if not page:
                return None
            n = fa_norm(word)
            ok = n == fa_norm(title) or any(n in fa_norm(v) for l in page['lines']
                                            for v in (l, l.replace('~', title), l.replace('~', title + ' ')))
            if not ok:
                return None
            return dict(name='ویکی‌واژه (fa.wiktionary)', url=f'https://fa.wiktionary.org/wiki/{title.replace(" ", "_")}',
                        ref=f'revision {page["revid"]}', license='CC BY-SA 4.0')
        if src == 'fawikt':
            if word not in self.fawk:
                return None
            return dict(name='ویکی‌واژه (fa.wiktionary)', url=f'https://fa.wiktionary.org/wiki/{word.replace(" ", "_")}',
                        license='CC BY-SA 4.0')
        return None


def build_ja_section(ctx, kind: str, version: int, today: str) -> dict:
    """kind = 'kinaye' | 'proverb'. ctx carries the helpers of build_slang.py."""
    rows = ctx.read_tsv(os.path.join(ctx.SRC, f'{kind}_ja.tsv'))
    cats_def = KINAYE_JA_CATS if kind == 'kinaye' else PROVERB_JA_CATS
    cats = {c[0] for c in cats_def}
    fas = ctx.fa_sources
    entries, seen = [], set()
    for r in rows:
        base = ctx.ja_headword(r, cats, section=kind)
        if base['id'] in seen:
            ctx.die(f'duplicate {base["id"]} in {kind}_ja')
        seen.add(base['id'])
        if not r['meaning'].strip():
            ctx.die(f'{r["head"]}: empty meaning')
        if not r['literal'].strip() and base['meaning_src'] == 'editor':
            ctx.die(f'{r["head"]}: editor rows need a literal meaning')
        eq = r.get('equiv', '').strip()
        equiv = None
        if eq == '-':
            equiv = dict(none=True)
        elif eq:
            where = fas.exists(eq)
            if not where:
                ctx.die(f'{r["head"]}: Persian equivalent «{eq}» not found in fa.wikiquote / en.wiktionary snapshots')
            equiv = dict(text=eq, src=where, ruby='')
        regs = base['register']
        cat = base['cat']
        base.update(
            section=kind, fa=r['meaning'], literal=r['literal'], equiv=equiv,
            voice='adult_neutral' if cat in ADULT_CATS or 'sexual' in regs else
                  ('cheerful' if 'cheerful' in regs or 'playful' in regs else 'neutral'))
        entries.append(base)
    title = {'kinaye': ('کنایه‌های ژاپنی', '日本語の慣用句・婉曲表現'), 'proverb': ('ضرب‌المثل‌های ژاپنی', '日本語のことわざ・四字熟語')}[kind]
    notice = {'kinaye': 'کنایه یعنی حرفی که معنی‌اش با کلمه‌هایش فرق دارد. معنی‌ها را از روی تعریف JMdict به فارسی ساده نوشته‌ایم (ترجمه‌ی ماشینی نیست). بدون سانسور.',
              'proverb': 'ضرب‌المثل‌ها با معنی ساده و مثال. اگر در فارسی مثل همسانی باشد، آن را هم آورده‌ایم؛ اگر نباشد می‌گوییم «ندارد».'}[kind]
    return dict(pack=f'{kind}-ja', schema=2, section=kind, version=version, generated=today, lang='ja', gloss_lang='fa',
                title_fa=title[0], title_ja=title[1], notice_fa=notice, licenses=ctx.JA_LICENSES,
                categories=[dict(id=c, fa=fa, ja=ja) for c, fa, ja in cats_def], entries=entries)


def build_fa_section(ctx, kind: str, version: int, today: str) -> dict:
    rows = ctx.read_tsv(os.path.join(ctx.SRC, f'{kind}_fa.tsv'))
    cats_def = KINAYE_FA_CATS if kind == 'kinaye' else PROVERB_FA_CATS
    cats = {c[0] for c in cats_def}
    fas = ctx.fa_sources
    rb = ctx.rb
    entries, seen = [], set()
    for i, r in enumerate(rows):
        w = r['word'].strip()
        if r['cat'] not in cats:
            ctx.die(f'{w}: bad category {r["cat"]}')
        src = fas.source(w, r['src'].strip())
        if not src:
            ctx.die(f'{w}: not found in its source {r["src"]}')
        regs = [x for x in r['register'].split(',') if x]
        if not regs or set(regs) - ctx.REGISTERS:
            ctx.die(f'{w}: bad register {regs}')
        fin = r['finglish'].strip()
        msrc = (r.get('meaning_src') or 'editor').strip()
        if msrc not in ('editor', 'source-def'):
            ctx.die(f'{w}: bad meaning_src {msrc}')
        if fin and not re.fullmatch(r"[a-z' \-]+", fin):
            ctx.die(f'{w}: Finglish must be plain lowercase latin: {fin!r}')
        req = ('finglish', 'literal', 'meaning', 'ex_fa', 'ex_ja') if msrc == 'editor' else ('meaning',)
        for fld in req:
            if not r[fld].strip():
                ctx.die(f'{w}: empty {fld}')
        has_ex = bool(r['ex_fa'].strip() and r['ex_ja'].strip())
        if not has_ex and (r['ex_fa'].strip() or r['ex_ja'].strip()):
            ctx.die(f'{w}: example needs both languages')
        key = fa_norm(w)
        if key in seen:
            ctx.die(f'duplicate {w} in {kind}_fa')
        seen.add(key)
        eq = r.get('equiv', '').strip()
        equiv = None
        if eq == '-':
            equiv = dict(none=True)
        elif eq:
            m = re.fullmatch(r'jm:(\d+)(?:/(\S+))?', eq)
            if not m:
                ctx.die(f'{w}: equiv must be jm:<seq>[/form], - or empty: {eq}')
            equiv = ctx.ja_equiv(m.group(1), m.group(2), w)
        cat = r['cat']
        entries.append(dict(
            id=f'{kind}-fa-{i + 1:03d}', section=kind, cat=cat, word=w, finglish=fin,
            finglish_basis=('wiktionary' if r['src'].strip() == 'enwikt' else 'editor') if fin else '', register=regs,
            meaning_src=msrc,
            ja=r['meaning'], ja_ruby=rb.annotate(r['meaning']), literal=r['literal'], literal_ruby=rb.annotate(r['literal']) if r['literal'] else '',
            equiv=equiv,
            ex=dict(fa=r['ex_fa'], ja=r['ex_ja'], ja_ruby=rb.annotate(r['ex_ja']), src='editor') if has_ex else None,
            voice='adult_neutral' if 'sexual' in regs else ('cheerful' if 'cheerful' in regs or 'playful' in regs else 'neutral'),
            sources=[src]))
    title = {'kinaye': ('کنایه‌های فارسی', 'ペルシア語の慣用句・遠回しな言い方'), 'proverb': ('ضرب‌المثل‌های فارسی', 'ペルシア語のことわざ')}[kind]
    notice = {'kinaye': '本当の意味は、ウィクショナリーなどの説明をもとに、やさしい日本語で書きました（機械翻訳ではありません）。無修正です。',
              'proverb': 'ことわざの意味と例文です。日本語に本当に近いことわざがあるときだけ、それをのせています。'}[kind]
    return dict(pack=f'{kind}-fa', schema=2, section=kind, version=version, generated=today, lang='fa', gloss_lang='ja',
                title_fa=title[0], title_ja=title[1], notice_ja=rb.annotate(notice),
                licenses=[dict(name='ویکی‌گفتاورد (fa.wikiquote)', license='CC BY-SA 4.0', url='https://fa.wikiquote.org'),
                          dict(name='English Wiktionary', license='CC BY-SA 4.0', url='https://en.wiktionary.org'),
                          dict(name='ویکی‌واژه (fa.wiktionary)', license='CC BY-SA 4.0', url='https://fa.wiktionary.org'),
                          dict(name='JMdict/EDICT, EDRDG', license='CC BY-SA 4.0', url='https://www.edrdg.org/edrdg/licence.html')],
                categories=[dict(id=c, fa=fa, ja=ja) for c, fa, ja in cats_def], entries=entries)
