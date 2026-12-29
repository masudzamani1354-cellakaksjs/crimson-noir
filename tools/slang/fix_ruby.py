"""Compound / single-kanji reading check for the slang, kinaye and proverb packs (2026-12-29).

The packs' furigana came from per-word SudachiPy readings split into JmdictFurigana segments, which left two faults:
  * compounds shown one kanji at a time: 苦《く》労《ろう》 instead of 苦労《くろう》;
  * numeral + counter read kanji by kanji: 一回《いちかい》 instead of 一回《いっかい》.

For every ruby string in the six packs this tool:
  1. joins adjacent ruby groups that touch (kanji only, nothing between) into one group, and also takes in bare
     kanji that touch a ruby group, so the whole kanji run is one word;
  2. checks each kanji-only group against JmdictFurigana (text -> readings):
       - (base, reading) is a dictionary pair            -> keep, as one group;
       - base is a dictionary word with ONE reading       -> use that reading (fixes 一回 いちかい → いっかい);
       - base is a dictionary word with several readings, none equal -> no furigana on it (never guessed), reported;
       - base is not a dictionary word (two words side by side) -> the original groups are kept as they were.
Readings are never invented: every reading written comes from JmdictFurigana.
  python3 tools/slang/fix_ruby.py <JmdictFurigana.json> [--write]
"""
from __future__ import annotations

import hashlib
import json
import re
import sys
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PACKS = ['slang_ja', 'slang_fa', 'kinaye_ja', 'kinaye_fa', 'proverb_ja', 'proverb_fa']
KANJI = re.compile(r'[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff々〆ヶ]')
TOKEN = re.compile(r'([^《》]+?)《([^《》]*)》')


def parse(s: str) -> list[list]:
    """-> list of [text, reading|None] segments; a ruby base is the trailing kanji run before 《."""
    out: list[list] = []
    pos = 0
    for m in TOKEN.finditer(s):
        pre, rt = m.group(1), m.group(2)
        # base = trailing kanji run of pre (markup is base《rt》 with kanji-only base in these packs)
        i = len(pre)
        while i > 0 and KANJI.match(pre[i - 1]):
            i -= 1
        if i == len(pre):  # non-kanji base: keep whole as ruby
            i = 0
        if s[pos:m.start()] + pre[:i]:
            out.append([s[pos:m.start()] + pre[:i], None])
        out.append([pre[i:], rt])
        pos = m.end()
    if pos < len(s):
        out.append([s[pos:], None])
    return out


def render(segs: list[list]) -> str:
    return ''.join(t if r is None else f'{t}《{r}》' for t, r in segs)


def all_kanji(t: str) -> bool:
    return bool(t) and all(KANJI.match(c) for c in t)


class Fixer:
    def __init__(self, jf):
        data = json.load(open(jf, encoding='utf-8-sig')) if isinstance(jf, str) else jf
        self.readings: dict[str, set[str]] = {}
        for e in data:
            self.readings.setdefault(e['text'], set()).add(e['reading'])
        self.seg: set[tuple[str, str]] = set()
        for e in data:
            segs = e['furigana']
            for i in range(len(segs)):
                b, r = '', ''
                for sg in segs[i:]:
                    if not sg.get('rt'):
                        break
                    b += sg['ruby']; r += sg['rt']
                    self.seg.add((b, r))
        self.changes: list[dict] = []
        self.dropped: list[dict] = []

    def fix(self, s: str, where: str) -> str:
        if '《' not in s:
            return s
        segs = parse(s)
        # split plain segments so bare kanji runs become their own segments
        fine: list[list] = []
        for t, r in segs:
            if r is not None:
                fine.append([t, r])
                continue
            for part in re.findall(r'[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff々〆ヶ]+|[^\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff々〆ヶ]+', t):
                fine.append([part, None])
        out: list[list] = []
        i = 0
        while i < len(fine):
            # a run of touching kanji segments containing at least one ruby group
            j = i
            while j < len(fine) and all_kanji(fine[j][0]):
                j += 1
            run = fine[i:j]
            if not run:
                out.append(fine[i]); i += 1; continue
            if not any(r is not None for _, r in run):
                out.extend(run); i = j; continue
            nxt = fine[j][0] if j < len(fine) else ''
            out.extend(self._run(run, where, nxt))
            i = j
        res = render(out)
        # merge plain neighbours
        return res

    def _keep(self, run, base, cur, where):
        if len(run) > 1:
            self.changes.append(dict(where=where, kind='join', before=render(run), after=f'{base}《{cur}》'))
        return [[base, cur]]

    def _okurigana(self, base: str, cur: str | None, nxt: str):
        """If base + leading kana of the next text is a dictionary word (a verb/adjective stem), return
        (tail, readings-of-the-stem); else None."""
        m = re.match(r'[\u3041-\u309f]{1,4}', nxt)
        if not m:
            return None
        kana = m.group(0)
        for n in range(len(kana), 0, -1):
            tail = kana[:n]
            rs = self.readings.get(base + tail)
            if rs:
                stems = {r[: len(r) - n] for r in rs if r.endswith(tail)}
                if stems:
                    return tail, stems
        return None

    def _run(self, run: list[list], where: str, nxt: str = '') -> list[list]:
        base = ''.join(t for t, _ in run)
        have_all = all(r is not None for _, r in run)
        cur = ''.join(r for _, r in run) if have_all else None
        if len(base) == 1:
            return run  # one kanji: its reading was verified per word with its okurigana; no standalone check
        words = self.readings.get(base)
        if have_all and words and cur in words:
            return self._keep(run, base, cur, where)
        ok = self._okurigana(base, cur, nxt)
        if ok:
            tail, stems = ok
            if have_all and cur in stems:
                return self._keep(run, base, cur, where)
            if len(stems) == 1:
                rd = next(iter(stems))
                self.changes.append(dict(where=where, kind='reading', before=render(run) + tail, after=f'{base}《{rd}》{tail}'))
                return [[base, rd]]
            if have_all and (base, cur) in self.seg:
                return self._keep(run, base, cur, where)
            self.dropped.append(dict(where=where, before=render(run) + tail, candidates=sorted(stems)))
            return [[base, None]]
        if words:
            if re.match(r'[\u3041-\u309f]', nxt) and nxt[0] not in 'はがをにでとものやへよね' and have_all:
                return run  # an inflected form we cannot take apart: left as it was
            last = next((r for _, r in reversed(run) if r is not None), '')
            fit = [c for c in words if c.endswith(last)] if last else []
            if len(fit) == 1 or len(words) == 1:
                rd = fit[0] if len(fit) == 1 else next(iter(words))
                self.changes.append(dict(where=where, kind='reading' if have_all else 'whole-word', before=render(run), after=f'{base}《{rd}》'))
                return [[base, rd]]
            if have_all and (base, cur) in self.seg:
                return self._keep(run, base, cur, where)
            if not have_all:
                return run
            self.dropped.append(dict(where=where, before=render(run), candidates=sorted(words)))
            return [[base, None]]
        if len(run) == 1:
            return run
        # not one dictionary word: try splitting the run into dictionary words left to right (longest first)
        out: list[list] = []
        k = 0
        while k < len(run):
            for e in range(len(run), k, -1):
                sub = run[k:e]
                b = ''.join(t for t, _ in sub)
                if e - k > 1 and b in self.readings:
                    out.extend(self._run(sub, where, nxt if e == len(run) else ''))
                    k = e
                    break
            else:
                out.append(run[k]); k += 1
        return out


def walk(o, fx: Fixer, where: str):
    if isinstance(o, dict):
        return {k: (fx.fix(v, f'{where}.{k}') if isinstance(v, str) and k.endswith('ruby') else walk(v, fx, f'{where}.{k}')) for k, v in o.items()}
    if isinstance(o, list):
        return [walk(v, fx, where) for v in o]
    return o


def main():
    fx = Fixer(sys.argv[1])
    write = '--write' in sys.argv
    report = {}
    man_p = ROOT / 'data/slang/packs_manifest.json'
    man = json.load(open(man_p)) if man_p.exists() else None
    for name in PACKS:
        p = ROOT / f'app/assets/content/{name}.json'
        pack = json.load(open(p, encoding='utf-8'))
        n0, d0 = len(fx.changes), len(fx.dropped)
        new_entries = [walk(e, fx, e.get('id', '?')) for e in pack['entries']]
        nc, nd = len(fx.changes) - n0, len(fx.dropped) - d0
        report[name] = dict(changes=nc, dropped=nd, version_before=pack['version'])
        if write and (nc or nd):
            pack['entries'] = new_entries
            pack['version'] += 1
            pack['generated'] = datetime.now(timezone.utc).strftime('%Y-%m-%d')
            body = json.dumps(pack, ensure_ascii=False, separators=(',', ':')).encode('utf-8')
            p.write_bytes(body)
            report[name]['version'] = pack['version']
            report[name]['sha256'] = hashlib.sha256(body).hexdigest()
            key = pack['pack']
            if man is not None and key in man:
                fp = hashlib.sha256(json.dumps({k: v for k, v in pack.items() if k not in ('version', 'generated')},
                                               ensure_ascii=False, sort_keys=True).encode()).hexdigest()
                man[key].update(version=pack['version'], sha256=report[name]['sha256'], bytes=len(body),
                                entries=len(pack['entries']), content=fp, generated=pack['generated'][:10])
    if write and man is not None:
        with open(man_p, 'w', encoding='utf-8') as f:
            json.dump(man, f, indent=1)
    out = ROOT / 'data/slang/ruby_fix_report.json'
    if write:
        json.dump(dict(summary=report, changes=fx.changes, dropped=fx.dropped), open(out, 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
    print(json.dumps(report, ensure_ascii=False, indent=1))
    kinds = {}
    for c in fx.changes:
        kinds[c['kind']] = kinds.get(c['kind'], 0) + 1
    print('kinds', kinds, 'dropped', len(fx.dropped))
    for c in [c for c in fx.changes if c['kind'] != 'join'][:40]:
        print(c)
    for d in fx.dropped[:30]:
        print('DROP', d)


if __name__ == '__main__':
    main()
