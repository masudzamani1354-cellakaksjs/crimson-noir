// 2. Furigana Generator («فوریگانا ساز» / ふりがなジェネレーター): paste Japanese → hiragana above every kanji word,
// entirely on the device (works offline):
//   reading sources, in order of trust: the correction dictionary (assets/voice/reading_corrections.json: names and
//   known exceptions) → Google Mecari (when its model is downloaded) → the dictionary engine (kuromoji + JmdictFurigana
//   + JMdict readings). Nothing is guessed: a word no source can read gets no ruby and is marked; a word with
//   several dictionary readings, or where Mecari and the dictionary disagree, is marked ambiguous and lists every
//   reading (tap it).
//   modes: all kanji / only kanji above a JLPT level (KANJIDIC2 JLPT levels from the offline dictionary) / off.
//   copy/export: 漢字(かんじ), HTML <ruby>, kana only.
// Persian side (for Japanese learners): Finglish above every Persian word, from the server with each spelling
// checked against the Persian letters (unchecked ones are left out); kept on the device afterwards.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/theme.dart';
import '../../audio/reading_guard.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import '../../romaji/kana_hepburn.dart' show isKanji;
import '../../romaji/romaji_engine.dart';
import '../dictionary/dict_db.dart';
import '../readings/mecari/mecari_device.dart';
import '../readings/mecari/mecari_models.dart';
import 'learn_core.dart';
import 'learn_widgets.dart';
import '../../core/mode/app_side.dart';

/// One word of the text with its reading for ruby.
class FuriToken {
  FuriToken(this.start, this.end, this.surface, this.reading, {this.alts = const [], this.source = '', this.unknown = false});
  final int start, end;
  final String surface;

  /// Hiragana reading (null = no ruby).
  final String? reading;

  /// Every reading that fits when it is ambiguous (first = the one shown).
  final List<String> alts;
  final String source; // 'correction' | 'mecari' | 'dict'
  /// A kanji word no source could read (shown without ruby, marked).
  final bool unknown;
  bool get ambiguous => alts.length > 1;
  bool get hasKanji => surface.runes.any(isKanji);
}

enum FuriMode { all, aboveLevel, off }

/// Builds the furigana of one sentence. [mecari] may be null (no model); [engine] is the dictionary engine's result.
List<FuriToken> buildFurigana(String text, RomajiResult engine, MecariAnalysis? mecari, ReadingCorrections corr) {
  final out = <FuriToken>[];
  // the dictionary engine's words with offsets
  final words = <(int, int, RomajiToken)>[];
  var at = 0;
  for (final t in engine.tokens) {
    if (t.surface.isEmpty) continue;
    final i = text.indexOf(t.surface, at);
    if (i < 0) continue;
    words.add((i, i + t.surface.length, t));
    at = i + t.surface.length;
  }
  final mt = (mecari != null && mecari.text == text) ? mecari.tokens : const <MecariToken>[];
  String? mecariReading(int s, int e) {
    final inside = [for (final m in mt) if (m.start >= s && m.end <= e) m];
    if (inside.isEmpty || inside.first.start != s || inside.last.end != e) return null;
    for (var k = 1; k < inside.length; k++) {
      if (inside[k].start != inside[k - 1].end) return null;
    }
    if (inside.any((m) => m.reading == null && needsRuby(m.surface))) return null;
    return inside.map((m) => m.reading ?? toHiragana(m.surface)).join();
  }

  var i = 0;
  var wi = 0;
  while (i < text.length) {
    final c = corr.at(text, i);
    if (c != null) {
      out.add(FuriToken(i, i + c.surface.length, c.surface, toHiragana(c.kana), source: 'correction'));
      i += c.surface.length;
      while (wi < words.length && words[wi].$2 <= i) {
        wi++;
      }
      continue;
    }
    while (wi < words.length && words[wi].$2 <= i) {
      wi++;
    }
    if (wi >= words.length) {
      out.add(FuriToken(i, text.length, text.substring(i), null));
      break;
    }
    final (s, e, t) = words[wi];
    if (s > i) {
      out.add(FuriToken(i, s, text.substring(i, s), null));
      i = s;
      continue;
    }
    if (s < i) {
      // a correction ended inside this word: the rest has no reading of its own
      final rest = text.substring(i, e);
      out.add(FuriToken(i, e, rest, null, unknown: needsRuby(rest)));
      i = e;
      wi++;
      continue;
    }
    final surface = text.substring(s, e);
    if (!needsRuby(surface)) {
      out.add(FuriToken(s, e, surface, null));
    } else {
      final dict = t.reading == null ? null : toHiragana(t.reading!);
      final cands = [for (final c in t.candidates) toHiragana(c.reading)];
      final mec = mecariReading(s, e);
      if (mec != null) {
        final alts = <String>{mec};
        if (t.ambiguous) alts.addAll(cands);
        if (dict != null && dict != mec && !t.uncertain) alts.add(dict); // the two sources disagree → show both
        out.add(FuriToken(s, e, surface, mec, alts: alts.length > 1 ? alts.toList() : const [], source: 'mecari'));
      } else if (dict != null && !t.uncertain) {
        out.add(FuriToken(s, e, surface, dict, alts: t.ambiguous ? cands : const [], source: 'dict'));
      } else {
        out.add(FuriToken(s, e, surface, null, unknown: true));
      }
    }
    i = e;
    wi++;
  }
  return out;
}

/// Whether [t] gets ruby in [mode] (aboveLevel: only words with a kanji harder than JLPT N[level], or not in JLPT).
bool showRuby(FuriToken t, FuriMode mode, int level, Map<String, int?> jlpt) {
  if (t.reading == null || mode == FuriMode.off) return false;
  if (mode == FuriMode.all) return true;
  for (final r in t.surface.runes) {
    if (!isKanji(r)) continue;
    final l = jlpt[String.fromCharCode(r)];
    if (l == null || l < level) return true; // N5=5 … N1=1: smaller number = harder
  }
  return false;
}

String furiganaParens(List<FuriToken> toks, bool Function(FuriToken) on) => toks.map((t) {
      if (!on(t)) return t.surface;
      return rubySegments(t.surface, t.reading).map((s) => s.ruby == null || s.ruby!.isEmpty ? s.base : '${s.base}(${s.ruby})').join();
    }).join();

String furiganaHtml(List<FuriToken> toks, bool Function(FuriToken) on) => toks.map((t) {
      final esc = t.surface.replaceAll('&', '&amp;').replaceAll('<', '&lt;');
      if (!on(t)) return esc;
      return rubySegments(t.surface, t.reading).map((s) => s.ruby == null || s.ruby!.isEmpty ? s.base : '<ruby>${s.base}<rt>${s.ruby}</rt></ruby>').join();
    }).join();

String furiganaKana(List<FuriToken> toks) => toks.map((t) => t.reading ?? t.surface).join();

class FuriganaToolScreen extends StatefulWidget {
  const FuriganaToolScreen({super.key, this.initialText = ''});
  final String initialText;
  @override
  State<FuriganaToolScreen> createState() => _FuriganaToolScreenState();
}

class _FuriganaToolScreenState extends State<FuriganaToolScreen> {
  String _text = '';
  bool _busy = false;
  List<List<FuriToken>> _lines = const [];
  String? _engineNote;
  FuriMode _mode = FuriMode.all;
  int _level = 4;
  final Map<String, int?> _jlpt = {};
  int _run = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_loadPrefs());
    if (widget.initialText.trim().isNotEmpty) unawaited(_go(widget.initialText.trim()));
  }

  Future<void> _loadPrefs() async {
    try {
      final p = await SharedPreferences.getInstance();
      setState(() {
        _mode = FuriMode.values.firstWhere((m) => m.name == p.getString('furi.mode'), orElse: () => FuriMode.all);
        _level = p.getInt('furi.level') ?? 4;
      });
    } catch (_) {}
  }

  Future<void> _savePrefs() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString('furi.mode', _mode.name);
      await p.setInt('furi.level', _level);
    } catch (_) {}
  }

  Future<void> _go(String text) async {
    final run = ++_run;
    setState(() {
      _text = text;
      _busy = true;
    });
    if (detectLang(text) == 'fa') {
      setState(() => _busy = false);
      return;
    }
    final corr = await ReadingCorrections.load();
    final sentences = [for (final para in splitParagraphs(text)) splitJapaneseSentences(para)];
    // phase 1: the dictionary engine alone (fast, offline) — shown at once
    final engines = <List<RomajiResult>>[];
    for (final para in sentences) {
      engines.add(await Future.wait(para.map(RomajiMemo.of)));
      if (run != _run || !mounted) return;
    }
    List<List<FuriToken>> build(List<List<MecariAnalysis?>>? mec) => [
          for (var p = 0; p < sentences.length; p++)
            () {
              final line = <FuriToken>[];
              for (var k = 0; k < sentences[p].length; k++) {
                final toks = buildFurigana(sentences[p][k], engines[p][k], mec?[p][k], corr);
                final base = line.isEmpty ? 0 : line.last.end;
                line.addAll([for (final t in toks) FuriToken(base + t.start, base + t.end, t.surface, t.reading, alts: t.alts, source: t.source, unknown: t.unknown)]);
              }
              return line;
            }(),
        ];
    final lines = build(null);
    setState(() {
      _lines = lines;
      _busy = false;
      _engineNote = L.t('خوانش‌ها از فرهنگ روی دستگاه (JMdict)؛ اگر مدل Mecari دانلود شده باشد، خوانش‌های وابسته به جمله هم اضافه می‌شوند.',
          '読みは端末内辞書（JMdict）から。Mecariモデルがあれば文脈に合わせた読みも加わります。');
    });
    unawaited(_loadJlpt(lines, run));
    // phase 2 (background): Google Mecari's contextual readings, when its model is on the device (or the text is
    // bundled content); the display is refined, never blocked
    unawaited(() async {
      try {
        final noMecari = await MecariDevice.instance.unavailable();
        final mec = <List<MecariAnalysis?>>[];
        var any = false;
        for (final para in sentences) {
          final row = <MecariAnalysis?>[];
          for (final s in para) {
            final a = await Mecari.analyze(s, allowDevice: noMecari == null);
            if (run != _run || !mounted) return;
            any = any || (a?.hasReadings ?? false);
            row.add(a);
          }
          mec.add(row);
        }
        if (!any || run != _run || !mounted) return;
        setState(() {
          _lines = build(mec);
          _engineNote = null;
        });
      } catch (_) {}
    }());
  }

  /// JLPT level of every kanji (offline dictionary), loaded after the text is shown; the level filter uses it.
  Future<void> _loadJlpt(List<List<FuriToken>> lines, int run) async {
    try {
      if (!await DictDb.instance.open()) return;
      for (final l in lines) {
        for (final t in l) {
          for (final r in t.surface.runes) {
            if (!isKanji(r)) continue;
            final ch = String.fromCharCode(r);
            _jlpt.putIfAbsent(ch, () => DictDb.instance.kanji(ch)?.jlpt);
          }
        }
      }
      if (run == _run && mounted) setState(() {});
    } catch (_) {}
  }

  bool _on(FuriToken t) => showRuby(t, _mode, _level, _jlpt);

  void _copy(String s, String what) {
    Clipboard.setData(ClipboardData(text: s));
    showCnSnack(context, L.t('کپی شد: $what', 'コピーしました：$what'), icon: Icons.copy_rounded, color: CN.accent);
  }

  @override
  Widget build(BuildContext context) {
    // separate drawers: the Persian side gets the furigana generator (Japanese text), the Japanese side its twin, the
    // Persian harakat + Finglish generator (Persian text). The other language's text gets a one-line note.
    final jaSide = L.ja;
    final lang = detectLang(_text);
    final wrongLang = _text.isNotEmpty && lang != null && lang != (jaSide ? 'fa' : 'ja');
    final all = [for (final l in _lines) ...l];
    final unknown = all.where((t) => t.unknown).length;
    final ambiguous = all.where((t) => t.ambiguous).length;
    return Scaffold(
      appBar: AppBar(title: Text(L.t('فوریگانا ساز', 'ペルシア語の母音記号（ハラカート）'))),
      body: ListView(
        padding: cnPagePadding(context, top: 8),
        children: [
          LearnInputCard(
            initial: widget.initialText,
            maxChars: 3000,
            minLines: 3,
            busy: _busy,
            actionLabel: L.t('ساختن', '作成'),
            hint: L.t('متن ژاپنی', 'ペルシア語の文'),
            onSubmit: _go,
          ),
          const SizedBox(height: 12),
          if (_text.isEmpty)
            GoldNote(
              key: const Key('furi-intro'),
              text: L.t('فوریگانا روی دستگاه و بدون اینترنت ساخته می‌شود و هیچ خوانشی حدس زده نمی‌شود: واژه‌ی چندخوانشی با رنگ جدا علامت می‌خورد.',
                  'ペルシア語の文に母音記号（ـَ ـِ ـُ）とローマ字読みをつけます。どちらも文字と照らして確かめ、合わないものは出しません。読みがはっきりしない言葉には母音記号をつけません。最初だけインターネットが必要です。'),
            )
          else if (wrongLang)
            WarnNote(
              key: const Key('furi-wrong-lang'),
              text: plainRuby(L.t('این ابزار برای متن ژاپنی است. برای ترجمه‌ی متن فارسی از «مترجم» استفاده کنید.',
                  'この道具はペルシア語の文に使います。日本語の文を訳すときは「翻訳《ほんやく》」を使ってください。')),
            )
          else if (jaSide)
            _PersianFinglish(text: _text)
          else ...[
            _modeBar(),
            const SizedBox(height: 10),
            if (_busy && _lines.isEmpty)
              const SkeletonCard(lines: 3)
            else
              Container(
                padding: const EdgeInsets.all(16),
                decoration: CN.card(radius: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, l) in _lines.indexed)
                      enter(Padding(padding: const EdgeInsets.only(bottom: 14), child: FuriLine(tokens: l, on: _on, size: 22)), i),
                  ],
                ),
              ),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              OutlinedButton.icon(key: const Key('furi-copy-parens'), onPressed: () => _copy(_lines.map((l) => furiganaParens(l, _on)).join('\n'), '漢字(かんじ)'), icon: const Icon(Icons.copy_rounded, size: 18), label: const Text('漢字(かんじ)', textDirection: TextDirection.ltr)),
              OutlinedButton.icon(key: const Key('furi-copy-html'), onPressed: () => _copy(_lines.map((l) => furiganaHtml(l, _on)).join('<br>\n'), 'HTML <ruby>'), icon: const Icon(Icons.code_rounded, size: 18), label: const Text('HTML <ruby>', textDirection: TextDirection.ltr)),
              OutlinedButton.icon(key: const Key('furi-copy-kana'), onPressed: () => _copy(_lines.map(furiganaKana).join('\n'), L.t('فقط کانا', 'かなのみ')), icon: const Icon(Icons.text_fields_rounded, size: 18), label: Text(L.t('فقط کانا', 'かなのみ'))),
            ]),
            const SizedBox(height: 10),
            if (ambiguous > 0)
              GoldNote(icon: Icons.help_outline_rounded, text: L.t('${faDigits(ambiguous)} واژه بیش از یک خوانش ممکن دارد (رنگ متفاوت)؛ رویش بزنید تا همه‌ی خوانش‌ها را ببینید.', '読みが複数あり得る語が $ambiguous 個あります（色付き）。タップで全候補を表示。')),
            if (unknown > 0) ...[
              const SizedBox(height: 8),
              WarnNote(text: L.t('${faDigits(unknown)} واژه در منابع روی دستگاه خوانش ندارد و بدون فوریگانا مانده (حدس زده نمی‌شود).', '端末内の情報源に読みがない語 $unknown 個はふりがなを付けていません（推測しません）。')),
            ],
            if (_engineNote != null) ...[const SizedBox(height: 8), Text(_engineNote!, style: TextStyle(fontSize: 12, color: CN.textDim))],
          ],
        ],
      ),
    );
  }

  Widget _modeBar() => Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SegmentedButton<FuriMode>(
            key: const Key('furi-mode'),
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: FuriMode.all, label: Text(L.t('همه', 'すべて'))),
              ButtonSegment(value: FuriMode.aboveLevel, label: Text(L.t('سخت‌تر از سطح', 'レベル以上'))),
              ButtonSegment(value: FuriMode.off, label: Text(L.t('خاموش', 'オフ'))),
            ],
            selected: {_mode},
            onSelectionChanged: (s) {
              setState(() => _mode = s.first);
              unawaited(_savePrefs());
            },
          ),
          if (_mode == FuriMode.aboveLevel)
            DropdownButton<int>(
              key: const Key('furi-level'),
              value: _level,
              items: [for (final l in [5, 4, 3, 2]) DropdownMenuItem(value: l, child: Text(L.t('بلدم تا N$l', 'N$lまで既知')))],
              onChanged: (v) {
                if (v == null) return;
                setState(() => _level = v);
                unawaited(_savePrefs());
              },
            ),
        ],
      );
}

/// One paragraph with ruby; ambiguous words in the candidate colour, unknown kanji words with a dotted underline.
class FuriLine extends StatelessWidget {
  const FuriLine({super.key, required this.tokens, required this.on, this.size = 20});
  final List<FuriToken> tokens;
  final bool Function(FuriToken) on;
  final double size;

  @override
  Widget build(BuildContext context) {
    final rubySize = (size * 0.5).clamp(10.0, 14.0);
    final spans = <InlineSpan>[];
    for (final t in tokens) {
      final color = t.ambiguous ? CN.candidate : CN.text;
      final base = JaText.style(size: size).copyWith(
        color: color,
        height: 1.2,
        decoration: t.unknown ? TextDecoration.underline : null,
        decorationStyle: TextDecorationStyle.dotted,
        decorationColor: CN.errorText,
      );
      final ruby = TextStyle(fontFamily: CN.jaFont, fontSize: rubySize, height: 1.1, color: t.ambiguous ? CN.candidate : CN.accentText, fontWeight: FontWeight.w600);
      Widget cell(String b, String? r) => Column(mainAxisSize: MainAxisSize.min, children: [
            Text(r ?? '', style: ruby, maxLines: 1, softWrap: false),
            Text(b, style: base),
          ]);
      final segs = on(t) ? rubySegments(t.surface, t.reading) : [(base: t.surface, ruby: null)];
      for (final s in segs) {
        final chars = s.ruby == null ? s.base.characters.toList() : [s.base];
        for (final ch in chars) {
          final w = cell(ch, s.ruby);
          spans.add(WidgetSpan(
            alignment: PlaceholderAlignment.bottom,
            child: t.ambiguous || t.unknown
                ? GestureDetector(onTap: () => _explain(context, t), child: MouseRegion(cursor: SystemMouseCursors.click, child: w))
                : w,
          ));
        }
      }
    }
    return Semantics(
      label: tokens.map((t) => t.reading == null ? t.surface : '${t.surface}(${t.reading})').join(),
      excludeSemantics: true,
      child: Directionality(textDirection: TextDirection.ltr, child: Text.rich(TextSpan(children: spans), textAlign: TextAlign.left)),
    );
  }

  void _explain(BuildContext context, FuriToken t) {
    showModalBottomSheet<void>(
      context: context,
      builder: (c) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(t.surface, textAlign: TextAlign.center, style: JaText.style(size: 34, weight: FontWeight.w700)),
          const SizedBox(height: 10),
          if (t.unknown)
            Text(L.t('هیچ منبع روی دستگاه خوانشی برای این واژه ندارد؛ چیزی حدس زده نمی‌شود.', '端末内のどの情報源にも読みがありません。推測はしません。'), textAlign: TextAlign.center)
          else ...[
            Text(L.t('خوانش‌های ممکن (اولی = نشان داده‌شده):', '考えられる読み（最初が表示中）：'), style: TextStyle(color: CN.textDim, fontSize: 13)),
            const SizedBox(height: 8),
            Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
              for (final (i, a) in t.alts.indexed)
                Chip(
                  label: Text('$a · ${readingToHepburn(a)}', style: JaText.style(size: 16, color: i == 0 ? CN.onAccent : CN.text)),
                  backgroundColor: i == 0 ? CN.accent : CN.surfaceHigh,
                ),
            ]),
            const SizedBox(height: 8),
            Text(
              t.source == 'mecari'
                  ? L.t('اولی از Mecari (با توجه به جمله)، بقیه از فرهنگ.', '最初はMecari（文脈から）、他は辞書から。')
                  : L.t('همه از فرهنگ JMdict؛ جمله به‌تنهایی یکی را قطعی نمی‌کند.', 'すべてJMdict由来。文だけでは確定できません。'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: CN.textFaint),
            ),
          ],
        ]),
      ),
    );
  }
}

/// Persian side (parity with furigana, for Japanese learners): each Persian word with its checked Finglish above it
/// and, optionally, written with harakat (fatha / kasra / damma / tashdid). Harakat are shown only when the server
/// verified them (same letters, vowels agreeing with the checked Finglish, and the model sure of the reading in this
/// sentence); a word that can be read two ways here is marked uncertain and stays unvocalized — never guessed.
class _PersianFinglish extends StatefulWidget {
  const _PersianFinglish({required this.text});
  final String text;
  @override
  State<_PersianFinglish> createState() => _PersianFinglishState();
}

class _PersianFinglishState extends State<_PersianFinglish> {
  bool _fin = true;
  bool _harakat = true;

  @override
  Widget build(BuildContext context) {
    final text = widget.text;
    return LearnLoader(
      key: ValueKey('fin:$text'),
      feature: 'finglish',
      text: text,
      lang: 'fa',
      skeletonLines: 3,
      builder: (context, r) {
        final words = jl(r.json['words']);
        final byStart = <int, Map<String, dynamic>>{};
        for (final w in words) {
          final s = jspan(w['s']);
          if (s == null || s.$1 < 0 || s.$2 > text.length) continue;
          byStart[s.$1] = {...w, 'end': s.$2};
        }
        final spans = <InlineSpan>[];
        final faStyle = langStyle('fa', size: 21, weight: FontWeight.w600);
        final finStyle = TextStyle(fontSize: 12, color: CN.accentText, fontWeight: FontWeight.w700, height: 1.1, letterSpacing: 0.3);
        final plain = StringBuffer();
        void flush() {
          if (plain.isEmpty) return;
          spans.add(TextSpan(text: plain.toString(), style: faStyle));
          plain.clear();
        }

        var i = 0;
        final vocalizedOut = StringBuffer();
        while (i < text.length) {
          final w = byStart[i];
          if (w == null) {
            plain.write(text[i]);
            vocalizedOut.write(text[i]);
            i++;
            continue;
          }
          flush();
          final end = w['end'] as int;
          final word = text.substring(i, end);
          final voc = w['vocalized'] as String?;
          final uncertain = w['uncertain'] == true;
          final shown = _harakat && voc != null ? voc : word;
          vocalizedOut.write(voc ?? word);
          spans.add(WidgetSpan(
            alignment: PlaceholderAlignment.bottom,
            child: GestureDetector(
              onTap: uncertain ? () => showCnSnack(context, L.t('خوانش این واژه در این جمله قطعی نیست؛ حرکت‌گذاری نشد.', 'この文ではこの語の読みが確定しないため、母音記号を付けていません。'), icon: Icons.help_outline_rounded, color: CN.candidate) : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 1),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  if (_fin) Text((w['finglish'] as String?) ?? ' ', style: finStyle, textDirection: TextDirection.ltr),
                  Text(
                    shown,
                    style: faStyle.copyWith(
                      color: uncertain && _harakat ? CN.candidate : null,
                      decoration: uncertain && _harakat ? TextDecoration.underline : null,
                      decorationStyle: TextDecorationStyle.dotted,
                      decorationColor: CN.candidate,
                    ),
                  ),
                ]),
              ),
            ),
          ));
          i = end;
        }
        flush();
        final rejected = (r.json['rejected'] as num?)?.toInt() ?? 0;
        final unsure = (r.json['uncertain'] as num?)?.toInt() ?? words.where((w) => w['uncertain'] == true).length;
        final fin = [for (final w in words) w['finglish'] as String? ?? '…'].join(' ');
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilterChip(key: const Key('fa-toggle-finglish'), selected: _fin, label: Text(L.t('فینگلیش', 'フィングリッシュ')), onSelected: (v) => setState(() => _fin = v)),
            FilterChip(key: const Key('fa-toggle-harakat'), selected: _harakat, label: Text(L.t('حرکت‌گذاری (اِعراب)', '母音記号（ハラカート）')), onSelected: (v) => setState(() => _harakat = v)),
          ]),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: CN.card(radius: 20),
            child: Directionality(textDirection: TextDirection.rtl, child: Text.rich(TextSpan(children: spans), key: const Key('finglish-ruby'))),
          ),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            LangSpeakButton(text, 'fa'),
            OutlinedButton.icon(
              key: const Key('fa-copy-finglish'),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: fin));
                showCnSnack(context, L.t('فینگلیش کپی شد', 'コピーしました'), icon: Icons.copy_rounded, color: CN.accent);
              },
              icon: const Icon(Icons.copy_rounded, size: 18),
              label: Text(L.t('کپی فینگلیش', 'フィングリッシュをコピー')),
            ),
            OutlinedButton.icon(
              key: const Key('fa-copy-harakat'),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: vocalizedOut.toString()));
                showCnSnack(context, L.t('متن حرکت‌دار کپی شد', '母音記号付きをコピーしました'), icon: Icons.copy_rounded, color: CN.accent);
              },
              icon: const Icon(Icons.text_fields_rounded, size: 18),
              label: Text(L.t('کپی با حرکت', '母音記号付きでコピー')),
            ),
          ]),
          const SizedBox(height: 8),
          if (unsure > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: GoldNote(icon: Icons.help_outline_rounded, text: L.t('${faDigits(unsure)} واژه در این جمله دو خوانش ممکن دارد یا بررسی نشد؛ با رنگ جدا علامت خورده و حرکت‌گذاری نشده (حدس زده نمی‌شود).', '$unsure 語は読みが確定しない、または検証できなかったため、色付きで示し母音記号は付けていません（推測しません）。')),
            ),
          GoldNote(
            text: L.t(
              trp('فینگلیش و حرکت‌ها با حروفِ همان واژه بررسی شده‌اند؛ ${rejected > 0 ? '${faDigits(rejected)} فینگلیش که جور نبود نشان داده نمی‌شود. ' : ''}حرکت فقط وقتی گذاشته می‌شود که با فینگلیش هم‌خوان باشد. بار اول اینترنت لازم است؛ بعد روی دستگاه می‌ماند.', 'ローマ字読みと母音記号は、その言葉の文字と照らして確かめています。${rejected > 0 ? '合わなかったローマ字読み ${rejected} 個は出していません。' : ''}母音記号は、ローマ字読みと合うときだけつけます。最初だけインターネットが必要で、そのあとは端末《たんまつ》に残ります。'),
              'フィングリッシュと母音記号は各語の文字と照合済み${rejected > 0 ? '（不一致 $rejected 件は非表示）' : ''}。母音記号はフィングリッシュと一致する場合のみ付けます。初回のみネット接続が必要で、その後は端末に保存されます。',
            ),
          ),
        ]);
      },
    );
  }
}
