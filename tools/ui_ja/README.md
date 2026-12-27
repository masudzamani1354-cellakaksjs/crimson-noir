# tools/ui_ja — the Japanese-speaker side's UI text

The Japanese side (`AppSide.ja`, see `app/lib/core/mode/app_side.dart`) shows plain Japanese everywhere. Labels in
code use `tr('فارسی', '日本語')` (or `trp` when the Japanese has ruby). Labels kept in const tables (part-of-speech
names, effect names, error kinds, voice names…) stay Persian in the table and go through `loc(fa)`, which looks the
Japanese up in `app/lib/core/mode/ja_catalog.dart` on the Japanese side.

Furigana: only on kanji that are not taught in elementary school, written as ruby markup `漢字《かな》`
(`plainRuby` draws it as 漢字（かな）). Never a guessed reading: every annotation must be a pair that JmdictFurigana
itself has (a whole entry, or a run of its kanji segments):

    python3 tools/ui_ja/check_ruby.py --jf path/to/JmdictFurigana.json      # exit 1 on any unverified reading

Finding Persian UI text still left (files listed in files.txt):

    cd tools/ui_ja && python3 extract.py > /tmp/todo.tsv     # file:line + literal of every Persian string not in tr()
    python3 cls_report.py                                     # which of them sit in const tables (need loc())

`dartstr.py` is a small Dart string-literal lexer used by both.
