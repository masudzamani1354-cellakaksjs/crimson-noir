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
        self.wqm_norm = [fa_norm(re.sub(r'<[^>]+>', '', x)) for x in self.wqm['lines']]  # captions may carry <small>
        self.enwk = json.load(open(os.path.join(src_dir, 'fa_wiktionary.json'), encoding='utf-8'))
        self.fawk = json.load(open(os.path.join(src_dir, 'fa_fawiktionary.json'), encoding='utf-8'))
        self.enwk_norm = {fa_norm(k): k for k in self.enwk}
        p = os.path.join(src_dir, 'fa_fawikt_lines.json')
        self.fawl = json.load(open(p, encoding='utf-8')) if os.path.exists(p) else {}
        p = os.path.join(src_dir, 'fa_wikiquote_kh.json')
        self.wqkh = json.load(open(p, encoding='utf-8')) if os.path.exists(p) else {'lines': []}
        self.wqkh_norm = [fa_norm(x) for x in self.wqkh['lines']]
        # proverbs-5 sources: Isfahani wikiquote page, Amini «هزار و یک سخن» (PD), Dehkhoda «امثال و حکم» (PD)
        p = os.path.join(src_dir, 'fa_wikiquote_isf.json')
        self.wqisf = json.load(open(p, encoding='utf-8')) if os.path.exists(p) else {'lines': []}
        p = os.path.join(src_dir, 'fa_hezar_sokhan.json')
        self.hezar = json.load(open(p, encoding='utf-8')) if os.path.exists(p) else {'pages': {}}
        p = os.path.join(src_dir, 'fa_dehkhoda_amsal.json')
        self.dk = json.load(open(p, encoding='utf-8')) if os.path.exists(p) else {'entries': []}
        p = os.path.join(src_dir, 'fa_wikipedia.json')
        self.fawp = json.load(open(p, encoding='utf-8')) if os.path.exists(p) else {}
        p = os.path.join(src_dir, 'enwikt_translations.json')
        self.entr = json.load(open(p, encoding='utf-8'))['pages'] if os.path.exists(p) else {}
        self.dk_by_page = {}
        for e in self.dk['entries']:
            self.dk_by_page.setdefault((e['vol'], e['page']), []).append((e['h'], e))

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
        if self.entr_page(text):
            return 'enwikt-tr'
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

    def entr_page(self, text: str) -> str | None:
        """The en.wiktionary English page whose translation table lists this Persian text (with a Japanese one)."""
        n = fa_norm(text)
        return next((pg for pg, v in self.entr.items() if any(fa_norm(f) == n for f in v['fa'])), None)

    def dk_entry(self, word: str, vol: int, page: int):
        """The Dehkhoda entry on vol/page whose headword is this word (exact after fa_norm, or the same saying with
        small spelling differences: >= 0.88 similar)."""
        import difflib
        n = fa_norm(word)
        best, br = None, 0.0
        for h, e in self.dk_by_page.get((vol, page), []):
            r = 1.0 if fa_norm(h) == n else difflib.SequenceMatcher(None, n, fa_norm(h)).ratio()
            if r > br:
                best, br = (h, e), r
        return best if best and br >= 0.88 else None

    def sources(self, word: str, src: str) -> list | None:
        """src may name several sources joined with '+' (each must hold the headword)."""
        out = []
        for s in src.split('+'):
            d = self.source(word, s.strip())
            if not d:
                return None
            out.append(d)
        return out

    def fa_meaning_ok(self, word: str, text: str, ref: str) -> dict | None:
        """The Persian meaning must be the source's own explanation of this headword; returns its citation."""
        n = fa_norm(text)
        if not n:
            return None
        if ref.startswith('dk:'):
            _, vol, page = ref.split(':')
            import difflib
            wn = fa_norm(word)
            hit = next(((h, e) for h, e in self.dk_by_page.get((int(vol), int(page)), [])
                        if fa_norm(e['def']) == n and (fa_norm(h) == wn or difflib.SequenceMatcher(None, wn, fa_norm(h)).ratio() >= 0.88)), None)
            if hit:
                return dict(name='دهخدا، امثال و حکم', ref=f'ج{_fa_num(vol)}، ص{_fa_num(page)} — «{hit[0]}»', url=hit[1]['url'], license='مالکیت عمومی (ایران)')
            return None
        if ref.startswith('fawikt:'):
            title = ref.split(':', 1)[1]
            page = self.fawl.get(title)
            def plain(l):  # the line without wiki markup ([[a|b]] → b, templates dropped), as slang5_fa.py quotes it
                l = re.sub(r'\{\{[^{}]*\}\}', '', l)
                return re.sub(r'\[\[(?:[^|\]]*\|)?([^\]]*)\]\]', r'\1', l).replace('←', ' ')
            if page and any(n in fa_norm(l) or n in fa_norm(plain(l)) for l in page['lines']):
                return dict(name='ویکی‌واژه (fa.wiktionary)', ref=f'«{title}»، revision {page["revid"]}', url=f'https://fa.wiktionary.org/wiki/{title.replace(" ", "_")}', license='CC BY-SA 4.0')
            return None
        if ref.startswith('fawp:'):
            page = self.fawp.get(ref.split(':', 1)[1])
            if page and any(n in fa_norm(l) for l in page['lines']):
                return dict(name='ویکی‌پدیا (fa.wikipedia)', ref=f'«{ref.split(":", 1)[1]}»، revision {page["revid"]}', url=page['url'], license='CC BY-SA 4.0')
            return None
        if ref in ('wq', 'wqkh', 'wqisf'):
            pool, doc = {'wq': (self.wq_norm + self.wqm_norm, self.wq), 'wqkh': (self.wqkh_norm, self.wqkh),
                         'wqisf': ([fa_norm(x) for x in self.wqisf['lines']], self.wqisf)}[ref]
            if any(n in x for x in pool):
                return dict(name='ویکی‌گفتاورد', ref=f'revision {doc.get("revid", "")}', url=doc.get('url'), license='CC BY-SA 4.0')
        return None

    def source(self, word: str, src: str) -> dict | None:
        if src.startswith('fawp:'):
            title = src.split(':', 1)[1]
            page = self.fawp.get(title)
            n = fa_norm(word)
            if not page or not any(n in fa_norm(l.replace('ـ', '')) for l in page['lines']):
                return None
            return dict(name='ویکی‌پدیا (fa.wikipedia)', url=page['url'], ref=f'«{title}»، revision {page["revid"]}', license='CC BY-SA 4.0')
        if src == 'wqisf':
            n = fa_norm(word)
            if not any(n == fa_norm(x) for x in self.wqisf['lines']):
                return None
            return dict(name='ویکی‌گفتاورد: ضرب‌المثل‌های اصفهانی', url=self.wqisf['url'], ref=f'revision {self.wqisf.get("revid", "")}', license='CC BY-SA 4.0')
        if src.startswith('hezar:'):
            pg = self.hezar['pages'].get(src.split(':', 1)[1])
            n = fa_norm(word)
            if not pg or not any(n == fa_norm(x) for x in pg['lines']):
                return None
            return dict(name='امیرقلی امینی، هزار و یک سخن (۱۲۹۹ ش)', url=self.hezar['url'],
                        ref=f'ویکی‌نبشته، برگهٔ {_fa_num(src.split(":", 1)[1])}، revision {pg["revid"]}', license='مالکیت عمومی (ایران)')
        if src.startswith('dk:'):
            _, vol, page = src.split(':')
            hit = self.dk_entry(word, int(vol), int(page))
            if not hit:
                return None
            return dict(name='دهخدا، امثال و حکم', url=hit[1]['url'], ref=f'ج{_fa_num(vol)}، ص{_fa_num(page)}', license='مالکیت عمومی (ایران)')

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


def _fa_num(x) -> str:
    return str(x).translate(str.maketrans('0123456789', '۰۱۲۳۴۵۶۷۸۹'))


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
            if where == 'enwikt-tr':
                pg = fas.entr_page(eq)
                equiv.update(via=pg, url=f'https://en.wiktionary.org/wiki/{pg.replace(" ", "_")}', revid=fas.entr[pg]['revid'])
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
        srcs = fas.sources(w, r['src'].strip())
        if not srcs:
            ctx.die(f'{w}: not found in its source {r["src"]}')
        regs = [x for x in r['register'].split(',') if x]
        if not regs or set(regs) - ctx.REGISTERS:
            ctx.die(f'{w}: bad register {regs}')
        fin = r['finglish'].strip()
        msrc = (r.get('meaning_src') or 'editor').strip()
        if msrc not in ('editor', 'source-def', 'none'):
            ctx.die(f'{w}: bad meaning_src {msrc}')
        if msrc == 'none' and (r['meaning'].strip() or r['literal'].strip() or r['ex_fa'].strip() or r['ex_ja'].strip()):
            ctx.die(f'{w}: a row without a Japanese meaning (none) carries no literal meaning or example either')
        fam, fams = (r.get('fa_meaning') or '').strip(), (r.get('fa_meaning_src') or '').strip()
        fa_src = None
        if fam:
            fa_src = fas.fa_meaning_ok(w, fam, fams)
            if not fa_src:
                ctx.die(f'{w}: Persian meaning not found as the explanation in its source {fams}')
        if fin and not re.fullmatch(r"[a-z' \-]+", fin):
            ctx.die(f'{w}: Finglish must be plain lowercase latin: {fin!r}')
        req = ('finglish', 'literal', 'meaning', 'ex_fa', 'ex_ja') if msrc == 'editor' else (('meaning',) if msrc == 'source-def' else ())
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
            **({'fa_meaning': fam, 'fa_meaning_src': fa_src} if fam else {}),
            ja=r['meaning'], ja_ruby=rb.annotate(r['meaning']) if r['meaning'] else '', literal=r['literal'], literal_ruby=rb.annotate(r['literal']) if r['literal'] else '',
            equiv=equiv,
            ex=dict(fa=r['ex_fa'], ja=r['ex_ja'], ja_ruby=rb.annotate(r['ex_ja']), src='editor') if has_ex else None,
            voice='adult_neutral' if 'sexual' in regs else ('cheerful' if 'cheerful' in regs or 'playful' in regs else 'neutral'),
            sources=srcs))
    title = {'kinaye': ('کنایه‌های فارسی', 'ペルシア語の慣用句・遠回しな言い方'), 'proverb': ('ضرب‌المثل‌های فارسی', 'ペルシア語のことわざ')}[kind]
    notice = {'kinaye': '日本語の意味は、出典の説明をもとに書いたものだけです（機械翻訳ではありません）。出典に意味がない言葉は「AIで意味を見る」で説明を読めます（AIの説明はまちがうことがあります）。無修正です。',
              'proverb': 'ことわざは出典（ウィキクォート・デホダー『アムサール・ヴァ・ヘカム』など）にあるものだけです。意味が出典にないものは「AIで意味を見る」で説明を読めます（AIの説明はまちがうことがあります）。'}[kind]
    # schema 3: rows may come without a Japanese meaning (meaning_src "none": the app offers a labelled AI explanation)
    # and with a Persian meaning quoted from a source (fa_meaning + fa_meaning_src). Older apps reject such packs and keep
    # their bundled copy.
    return dict(pack=f'{kind}-fa', schema=3, section=kind, version=version, generated=today, lang='fa', gloss_lang='ja',
                title_fa=title[0], title_ja=title[1], notice_ja=rb.annotate(notice),
                licenses=[dict(name='ویکی‌گفتاورد (fa.wikiquote)', license='CC BY-SA 4.0', url='https://fa.wikiquote.org'),
                          dict(name='English Wiktionary', license='CC BY-SA 4.0', url='https://en.wiktionary.org'),
                          dict(name='ویکی‌واژه (fa.wiktionary)', license='CC BY-SA 4.0', url='https://fa.wiktionary.org'),
                          dict(name='JMdict/EDICT, EDRDG', license='CC BY-SA 4.0', url='https://www.edrdg.org/edrdg/licence.html'),
                          dict(name='دهخدا، امثال و حکم (۱۳۰۸–۱۳۱۱ ش)', license='مالکیت عمومی در ایران (درگذشت ۱۳۳۴ ش)', url='https://ablibrary.net/books/14677'),
                          dict(name='امیرقلی امینی، هزار و یک سخن (۱۲۹۹ ش)، ویکی‌نبشته', license='مالکیت عمومی در ایران', url='https://fa.wikisource.org')],
                categories=[dict(id=c, fa=fa, ja=ja) for c, fa, ja in cats_def], entries=entries)
