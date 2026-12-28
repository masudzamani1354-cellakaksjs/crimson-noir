#!/usr/bin/env python3
"""Extracts the Persian lemmas of English Wiktionary (kaikki.org Wiktextract dump, CC BY-SA 4.0) into
data/fa_dict/wikt_fa.jsonl.gz: word, Wiktionary's vowelled spelling, part of speech, English meanings, and the reading
of the word's Iranian (formal) pronunciation as Wiktionary gives it in IPA, written in the app's Latin style
(ā a e o i u, sh kh gh zh ch, ' for ʔ inside a word). A word with no Iranian IPA gets no reading (the headword
romanizations of Wiktionary are often Classical Persian, e.g. kitāb, so they are not used).

    curl -O https://kaikki.org/dictionary/Persian/kaikki.org-dictionary-Persian.jsonl
    python3 tools/dict_fa/extract_wikt_fa.py kaikki.org-dictionary-Persian.jsonl data/fa_dict/wikt_fa.jsonl.gz
"""
import gzip, json, re, sys, unicodedata

MAP = [('j', 'y'),  # IPA j = y — first, before 'j' is produced from d͡ʒ
       ('d͡ʒ', 'j'), ('t͡ʃ', 'ch'), ('dʒ', 'j'), ('tʃ', 'ch'), ('ɒː', 'ā'), ('ɑː', 'ā'), ('ɒ', 'ā'), ('ɑ', 'ā'), ('æ', 'a'),
       ('ǽ', 'a'), ('iː', 'i'), ('uː', 'u'), ('ː', ''), ('ʃ', 'sh'), ('ʒ', 'zh'), ('χ', 'kh'), ('x', 'kh'), ('ɢ', 'gh'),
       ('ɣ', 'gh'), ('ʁ', 'gh'), ('q', 'gh'), ('ɡ', 'g'), ('ɦ', 'h'), ('ɹ', 'r'), ('ɾ', 'r'), ('ʔ', "'"), ('ŋ', 'n'),
       ('ɱ', 'm'), ('ɲ', 'n'), ('ɴ', 'n'), ('é', 'e'), ('í', 'i'), ('ó', 'o'), ('ú', 'u'), ('â', 'ā')]
SKIP_POS = {'name', 'suffix', 'prefix', 'character', 'symbol', 'infix', 'interfix', 'abbrev', 'romanization'}


def ipa2lat(s):
    """Iranian IPA → Latin reading, or None when a sound is not one of the mapped ones (then nothing is shown)."""
    s = unicodedata.normalize('NFD', s)
    s = re.sub(r'\([^)]*\)', '', s)
    s = re.sub(r'[\[\]/.ˈˌ‿~ʰʱʲ\u0325\u032a\u0301\u0300\u0329\u031a]', '', s)
    s = unicodedata.normalize('NFC', s)
    for a, b in MAP:
        s = s.replace(a, b)
    s = s.replace('\u0361', '')
    s = re.sub(r"(^|\s)'", r'\1', s)  # a word-initial glottal stop is not written (āb, emām)
    if re.search(r"[^a-zā' -]", s):
        return None
    return s.strip()


def main(src, dst):
    n = r = 0
    with gzip.open(dst, 'wt', encoding='utf-8', compresslevel=9) as out:
        for line in open(src, encoding='utf-8'):
            d = json.loads(line)
            if d.get('pos') in SKIP_POS:
                continue
            senses = [s for s in d.get('senses', []) if not s.get('form_of') and not s.get('alt_of') and 'form-of' not in (s.get('tags') or [])]
            gl = []
            for s in senses:
                g = (s.get('glosses') or [''])[-1]
                if g and g not in gl:
                    gl.append(g[:120])
            if not gl:
                continue
            forms = d.get('forms', [])
            can = next((f['form'] for f in forms if 'canonical' in (f.get('tags') or [])), '')
            ipa = [s['ipa'] for s in d.get('sounds', []) if s.get('ipa') and 'Iran' in (s.get('tags') or []) and 'formal' in (s.get('tags') or [])]
            lat = ipa2lat(ipa[0]) if ipa else None
            r += bool(lat)
            out.write(json.dumps({'w': d['word'], 'v': can, 'r': lat or '', 'ipa': ipa[0] if ipa else '', 'pos': d.get('pos', ''), 'en': gl[:3]}, ensure_ascii=False) + '\n')
            n += 1
    print(n, 'lemmas,', r, 'with an Iranian reading')


if __name__ == '__main__':
    assert ipa2lat('[d͡ʒe.ɦɒ́ːd̪̥]') == 'jehād' and ipa2lat('[ɡ̥oɹ.bé]') == 'gorbe' and ipa2lat('[mo.ʔæz.zen]') == "mo'azzen"
    main(sys.argv[1], sys.argv[2])
