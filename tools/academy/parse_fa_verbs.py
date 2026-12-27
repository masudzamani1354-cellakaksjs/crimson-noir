#!/usr/bin/env python3
"""tools/academy/out/fa_verbs_raw.json (fetch_fa_verbs.py) ->
  app/assets/content/fa_verbs.json  : verb list for the Persian conjugation engine (infinitive, past stem, present
                                      stem literary + colloquial Tehrani with translits, English sense, source URL)
  app/test/fixtures/fa_conj_reference.json.gz : the rendered Wiktionary tables (literary + colloquial) as reference.
Only verbs whose page has a rendered conjugation table are kept: the stems come from that table, never guessed.
Source: en.wiktionary.org (CC BY-SA 4.0), page URL per verb."""
import gzip, html, json, pathlib, re
HERE = pathlib.Path(__file__).parent
ROOT = HERE.parents[1]

# Wiktionary entries that are not standard Iranian verbs (خندسن: a dialect/typo entry)
SKIP = {'خندسن'}
ROWS = {'present': 'pres', 'aorist': 'aorist', 'present (imperfect)': 'pres', 'present progressive': 'pres_prog', 'present perfect': 'pres_perf',
        'past': 'past', 'past (imperfect)': 'past_impf', 'past progressive': 'past_prog', 'pluperfect': 'pluperf',
        'future': 'future', 'imperative': 'imp'}


def cell(td):
    fa = ' '.join(re.sub(r'<[^>]+>', '', m) for m in re.findall(r'<span class="Arab"[^>]*>(.*?)</span>', td, re.S))
    tr = ' '.join(re.sub(r'<[^>]+>', '', m) for m in re.findall(r'<span lang="fa-Latn"[^>]*>(.*?)</span>', td, re.S))
    n = lambda x: re.sub(r'\s+', ' ', html.unescape(x)).strip()
    return n(fa), n(tr)


def tables(h):
    out = []
    for part in re.split(r'(?=<div class="inflection-table-wrapper)', h):
        if 'Conjugation of' not in part:
            continue
        head = re.sub(r'<[^>]+>', '', part[part.find('Conjugation of'):part.find('Conjugation of') + 1500])
        kind = 'literary' if 'literary Iranian Persian' in head else ('colloquial' if 'colloquial Tehrani' in head else 'other')
        stems = {}
        for k, lab in (('prs', 'present'), ('pst', 'past')):
            mm = re.search(r'<th[^>]*>\s*' + lab + r'\s*</th>\s*<td[^>]*>(.*?)</td>', part, re.S)
            if mm:
                stems[k] = cell(mm.group(1))
        rows = {}
        section = None
        for tr in re.findall(r'<tr>(.*?)</tr>', part, re.S):
            ths = [re.sub(r'<[^>]+>', '', x).strip() for x in re.findall(r'<th[^>]*>(.*?)</th>', tr, re.S)]
            tds = re.findall(r'<td[^>]*>(.*?)</td>', tr, re.S)
            if any(t in ('indicative', 'subjunctive') for t in ths):
                section = 'subj' if 'subjunctive' in ths else 'ind'
            lab = ths[-1] if ths else None
            if lab is None or len(tds) < 2:
                continue
            key = ROWS.get(lab)
            if key is None:
                continue
            if section == 'subj' and key in ('pres', 'past'):
                key = 'subj_' + key
            if key == 'imp':
                rows[key] = [cell(td) for td in tds]
            elif len(tds) == 6:
                rows[key] = [cell(td) for td in tds]
        out.append({'kind': kind, 'stems': stems, 'rows': rows})
    return out


def main():
    raw = json.load(open(HERE / 'out/fa_verbs_raw.json', encoding='utf-8'))
    verbs, ref = [], []
    for v in raw:
        if not v.get('tables'):
            continue
        ts = tables(v['tables'])
        lit = next((t for t in ts if t['kind'] == 'literary'), None)
        col = next((t for t in ts if t['kind'] == 'colloquial'), None)
        if not lit or 'pres' not in lit['rows'] or 'past' not in lit['rows']:
            continue
        # stems: past = the 3sg past form of the table; present = the entry's {{fa-verb|prstem=|tr2=}}
        pst = lit['rows']['past'][2]
        # the table's own present stem first (what its forms are built on), else the entry's {{fa-verb|prstem=}}
        prs = lit['stems'].get('prs') or ((v['prstem'], v['prtr']) if v.get('prstem') and v.get('prtr') and '{' not in v['prtr'] else None)
        if not prs or not pst[0]:
            continue
        prs = (re.sub(r'\[\[|\]\]', '', prs[0]), re.split(r',| or ', prs[1])[0].strip())
        if len(prs[0].split(' ')) != len(prs[1].split(' ')):
            continue
        if len(prs[0].split(' ')) > 2 or len(pst[0].split(' ')) > 2:
            continue  # multi-word preverbs (دربر گرفتن) are left to the phrase lessons
        lit['stems'] = {'pst': pst, 'prs': prs}
        if col and 'prs' not in col['stems']:
            col = None
        sense = re.sub(r'^[}\s]+', '', re.sub(r'\{\{[^}]*\}\}|\[\[(?:[^|\]]*\|)?([^\]]*)\]\]', lambda m: m.group(1) or '', v['sense'] or '')).strip(' .;')
        e = {'inf': v['inf'], 'pst': lit['stems']['pst'][0], 'pst_tr': lit['stems']['pst'][1],
             'prs': lit['stems']['prs'][0], 'prs_tr': lit['stems']['prs'][1], 'en': sense[:80], 'src': v['url']}
        if v['inf'] in SKIP:
            continue
        if col:
            e['prs_c'], e['prs_c_tr'] = col['stems']['prs']
            # when the table's spoken forms are built on a shorter stem than its header shows (نشین → شین), take
            # the stem from the 1st person singular form itself
            a1 = col['rows'].get('aorist', [None])[0]
            c0 = e['prs_c'].split(' / ')[-1]
            if a1 and a1[0] and not c0.endswith(('ه', 'ا')) and a1[0] != c0 + 'م' and a1[0].endswith('م') and a1[1].endswith('am'):
                e['prs_c'], e['prs_c_tr'] = a1[0][:-1], re.sub('\u0301', '', a1[1])[:-2]
            if 'past' in col['rows'] and col['rows']['past'][2][0]:
                e['pst_c'], e['pst_c_tr'] = col['rows']['past'][2]
        # only the Iranian scheme (â, no ā/ē/ō/ī): entries written in the classical/Dari scheme are left out
        if re.search(r'[āēōī]', e['prs_tr'] + e['pst_tr'] + e.get('prs_c_tr', '') + e.get('pst_c_tr', '')):
            continue
        verbs.append(e)
        ref.append({'inf': v['inf'], 'lit': lit['rows'], 'col': col['rows'] if col else None})
    verbs.sort(key=lambda e: e['inf'])
    (ROOT / 'app/assets/content/fa_verbs.json').write_text(json.dumps(
        {'version': 1, 'updated': '2026-12-27', 'source': 'en.wiktionary.org Persian verb entries and conjugation tables (CC BY-SA 4.0)',
         'sources': [{'title': 'Wiktionary: Category:Persian verbs', 'url': 'https://en.wiktionary.org/wiki/Category:Persian_verbs'}],
         'verbs': verbs}, ensure_ascii=False, separators=(',', ':')), encoding='utf-8')
    with gzip.open(ROOT / 'app/test/fixtures/fa_conj_reference.json.gz', 'wt', encoding='utf-8') as f:
        json.dump({'source': 'en.wiktionary.org fa-conj tables (CC BY-SA 4.0)', 'verbs': ref}, f, ensure_ascii=False, separators=(',', ':'))
    print(len(verbs), 'verbs;', sum(1 for r in ref if r['col']), 'with colloquial')


main()
