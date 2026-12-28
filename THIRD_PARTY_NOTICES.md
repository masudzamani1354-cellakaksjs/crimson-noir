# Third-party notices

Crimson Noir's own source code (app, backend, tools) is licensed under the GNU General Public License v3.0 or
later (see `LICENSE`). The app links sherpa-onnx 1.13.8 together with espeak-ng (GPL-3.0-or-later) for the offline
Persian voice, so the app as distributed is GPL-3.0. Everything below keeps its own license; data derived from a
share-alike source (JMdict, KANJIDIC2, KanjiVG, Wiktionary, Wikiquote) stays under that source's license.

## Engines and libraries

| Component | Use | License / terms |
|---|---|---|
| sherpa-onnx 1.13.8 (k2-fsa) | offline Persian TTS runtime | Apache-2.0 |
| espeak-ng (inside sherpa-onnx, plus `espeak-ng-data` in each Piper pack) | phonemizer for Piper | GPL-3.0-or-later |
| ONNX Runtime 1.28.2 (via sherpa-onnx) and VOICEVOX's ONNX Runtime 1.17.3 build | inference | MIT / VOICEVOX ONNX Runtime terms (https://github.com/VOICEVOX/onnxruntime-builder) |
| VOICEVOX CORE 0.17.x | on-device Japanese TTS | MIT; voice models (VVM) under the VOICEVOX voice library terms, see below |
| Open JTalk + its dictionary (open_jtalk_dic_utf_8-1.11) | Japanese text analysis for VOICEVOX | Modified BSD |
| Google Mecari (models-20261223) | furigana and pitch accent | Apache-2.0, full notice in `app/assets/mecari/NOTICE.txt` and `LICENSE-Apache-2.0.txt` (Mecari is not an official Google product; the C ABI comes from the unofficial pymecari/uMecari projects, Apache-2.0) |
| kuromoji (Dart port) + IPADIC | romaji fallback | MIT / Apache-2.0 + IPADIC license |
| WORLD vocoder | style mixer | Modified BSD |
| Irodori-TTS (Aratako/Irodori-TTS, checkpoint Irodori-TTS-v5-Small) | dialogue clips generated offline (`packs-irodori-v1` release) | MIT |
| Flutter and Dart packages | app framework | BSD-3-Clause and each package's own license (listed in the app's licenses page) |

## Voices

### VOICEVOX characters
Generated audio must credit each character as `VOICEVOX:<name>`; the app shows these on its Credits screen and
follows each character's terms of use (https://voicevox.hiroshiba.jp/, each character's own terms page).
Characters used: VOICEVOX:四国めたん, VOICEVOX:ずんだもん, VOICEVOX:九州そら, VOICEVOX:東北きりたん,
VOICEVOX:冥鳴ひまり, VOICEVOX:玄野武宏, VOICEVOX:白上虎太郎, VOICEVOX:青山龍星, VOICEVOX:剣崎雌雄,
VOICEVOX:雀松朱司, VOICEVOX:満別花丸, VOICEVOX:中部つるぎ, VOICEVOX:ちび式じい.
Officially-minor characters are never paired with seductive styles (app policy).

### Piper Persian voices (downloaded in the app from the sherpa-onnx `tts-models` release)
- fa_IR-amir-medium, fa_IR-ganji-medium: Piper models, training data CC0 (datacula).
- fa-haaniye_low: CC0 (Mycroft mimic3-voices).
- Not offered: fa_IR-gyro (unclear license), fa_IR-magnoliasis (dataset has no license).

### Microsoft Edge read-aloud voices (Dilara, Farid, Nanami, Keita)
Reached through the backend using the public client token of Edge's read-aloud feature. This is an **unofficial**
use of a Microsoft service, not endorsed by Microsoft, and can stop working at any time; the app labels it and
falls back to the offline voices.

### Gemini
Translations, explanations and optional emotional Persian TTS come from Google Gemini through the user's own
backend and API key, under Google's Gemini API terms. AI output is labelled in the app.

## Data

| Data | License |
|---|---|
| JMdict (`JMdict_e_examp`) and KANJIDIC2, Electronic Dictionary Research and Development Group (EDRDG) | CC BY-SA 4.0 (https://www.edrdg.org/edrdg/licence.html) |
| JmdictFurigana (Doublevil) | CC BY-SA 4.0 |
| Data derived from the above: Persian glosses (`dict_fa`), `data/kanji_fa.json`, reading tables, slang/proverb entries taken from JMdict senses | CC BY-SA 4.0 |
| Tatoeba example sentences (https://tatoeba.org) | CC BY 2.0 FR |
| KanjiVG (Ulrich Apel) | CC BY-SA 3.0 |
| JLPT lists by Jonathan Waller (tanos.co.uk) via stephenmk/yomitan-jlpt-vocab; davidluzgouveia/kanji-data | CC BY / CC BY-SA 4.0; MIT |
| Wiktionary (ja/en/fa) and Wikiquote material used for slang, کنایه and proverb lists and their sources | CC BY-SA (3.0/4.0); each entry keeps its source link |
| Persian dictionary of the Japanese side (`data/fa_dict/*`, `app/assets/content/fa_dict.json.gz`): English Wiktionary Persian entries and translation tables, extracted by kaikki.org (Wiktextract, dump of 2026-10-30) | CC BY-SA 4.0; each meaning labelled with its source in the app |
| Wikivoyage Persian phrasebook (reference for checking the Japanese side's phrasebook wording; nothing copied) | CC BY-SA 4.0 |
| Wikipedia material cited in the Academy (culture, particles, verbs) | CC BY-SA 4.0; sources listed in each content file |

Full per-table source list: `app/assets/db/SOURCES.md`. JLPT levels are unofficial.

## Fonts
- Noto Sans JP: SIL Open Font License 1.1 (`app/assets/fonts/OFL-NotoSansJP.txt`).
- Vazirmatn: SIL Open Font License 1.1 (`app/assets/fonts/OFL-Vazirmatn.txt`).
