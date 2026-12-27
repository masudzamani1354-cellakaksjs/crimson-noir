// Furigana (ruby above kanji) and pitch-accent notation from Google Mecari.
//   FuriganaText      — the Japanese line with each kanji run's reading above it (Mecari's own split).
//   PitchAccentLine   — every accent phrase as kana with the standard line notation: the line sits high over
//                       high morae and low under low ones, and ꜜ marks the downstep (where the pitch falls).
//   MecariToggles     — the two switches (فوریگانا / آکسان), app-wide, plus the credit line.
//   MecariTextView    — free text (translator, «جمله‌ی خودم»): sentence by sentence from the on-device engine,
//                       or an honest note when the engine or its model is not on the phone.
// Japanese is always laid out LTR inside the RTL app; colours are CN.* only; animation is off under reduced motion.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../app/theme.dart';
import '../../../core/widgets/cn_widgets.dart';
import '../../../core/widgets/ja_text.dart';
import 'mecari_device.dart';
import 'mecari_models.dart';
import '../../../core/mode/app_side.dart';

const kMecariCreditFa = 'خوانش و آکسان: Google Mecari (Apache-2.0)';

/// App-wide switches (prefs `mecari.furigana`, `mecari.pitch`; both on by default).
class MecariPrefs {
  MecariPrefs._();
  static final ValueNotifier<bool> furigana = ValueNotifier(true);
  static final ValueNotifier<bool> pitch = ValueNotifier(true);
  static final Listenable both = Listenable.merge([furigana, pitch]);

  static Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      furigana.value = p.getBool('mecari.furigana') ?? true;
      pitch.value = p.getBool('mecari.pitch') ?? true;
    } catch (_) {}
  }

  static Future<void> set({bool? showFurigana, bool? showPitch}) async {
    if (showFurigana != null) furigana.value = showFurigana;
    if (showPitch != null) pitch.value = showPitch;
    try {
      final p = await SharedPreferences.getInstance();
      if (showFurigana != null) await p.setBool('mecari.furigana', showFurigana);
      if (showPitch != null) await p.setBool('mecari.pitch', showPitch);
    } catch (_) {}
  }
}

// ------------------------------------------------------------------------------------------------- furigana

/// The Japanese text with ruby above every kanji run that Mecari gave a reading for.
class FuriganaText extends StatelessWidget {
  const FuriganaText(this.analysis, {super.key, this.size = 18, this.color, this.highlight});
  final MecariAnalysis analysis;
  final double size;
  final Color? color;

  /// Optional [start, end) to highlight (karaoke).
  final (int, int)? highlight;

  @override
  Widget build(BuildContext context) {
    final base = JaText.style(size: size).copyWith(color: color ?? CN.text, height: 1.25);
    final rubySize = (size * 0.52).clamp(10.0, 14.0);
    final ruby = TextStyle(fontFamily: CN.jaFont, fontSize: rubySize, height: 1.15, color: CN.accentText, fontWeight: FontWeight.w500);
    final spans = <InlineSpan>[];
    var cursor = 0;
    final text = analysis.text;
    Widget cell(String b, String? r) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(r ?? '', style: ruby, maxLines: 1, softWrap: false),
            Text(b, style: base),
          ],
        );
    void plain(String s) {
      for (final ch in s.characters) {
        spans.add(WidgetSpan(alignment: PlaceholderAlignment.bottom, child: cell(ch, null)));
      }
    }

    final labels = <String>[];
    for (final t in analysis.tokens) {
      if (t.start < cursor || t.end > text.length) continue;
      if (t.start > cursor) plain(text.substring(cursor, t.start));
      for (final s in rubySegments(t.surface, t.reading)) {
        if (s.ruby == null) {
          plain(s.base);
        } else {
          labels.add('${s.base}: ${s.ruby}');
          // a ruby wider than its base keeps the base centred under it; the pair never splits across lines
          spans.add(WidgetSpan(alignment: PlaceholderAlignment.bottom, child: cell(s.base, s.ruby)));
        }
      }
      cursor = t.end;
    }
    if (cursor < text.length) plain(text.substring(cursor));
    return Semantics(
      label: labels.isEmpty ? text : tr('$text — ${labels.join('، ')}', '$text — ${labels.join('、')}'),
      excludeSemantics: true,
      child: Directionality(textDirection: TextDirection.ltr, child: Text.rich(TextSpan(children: spans), textAlign: TextAlign.left)),
    );
  }
}

// ------------------------------------------------------------------------------------------------- pitch

/// Every accent phrase of [analysis]: kana with the high/low line and ꜜ at the downstep.
class PitchAccentLine extends StatelessWidget {
  const PitchAccentLine(this.analysis, {super.key, this.size = 15});
  final MecariAnalysis analysis;
  final double size;

  @override
  Widget build(BuildContext context) {
    final phrases = [for (final p in analysis.phrases) if (p.kana.isNotEmpty) p];
    if (phrases.isEmpty) return const SizedBox.shrink();
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Wrap(
        spacing: size * 0.7,
        runSpacing: 4,
        children: [for (final p in phrases) PitchPhrase(p, size: size)],
      ),
    );
  }
}

/// One accent phrase in line notation.
class PitchPhrase extends StatelessWidget {
  const PitchPhrase(this.phrase, {super.key, this.size = 15});
  final AccentPhrase phrase;
  final double size;

  @override
  Widget build(BuildContext context) {
    final moras = phrase.moras;
    final style = TextStyle(fontFamily: CN.jaFont, fontSize: size, height: 1.2, color: CN.textDim);
    final mark = TextStyle(fontFamily: CN.jaFont, fontSize: size, height: 1.2, color: CN.accentText, fontWeight: FontWeight.w700);
    final widths = [for (final m in moras) size * (m.characters.length > 1 ? 1.45 : 1.02)];
    final markW = size * 0.5;
    final highs = pitchPattern(moras.length, phrase.nucleus);
    final n = phrase.nucleus;
    final cells = <Widget>[];
    for (var i = 0; i < moras.length; i++) {
      cells.add(SizedBox(width: widths[i], child: Text(moras[i], style: style, textAlign: TextAlign.center, maxLines: 1, softWrap: false)));
      if (n >= 1 && i == n - 1) cells.add(SizedBox(width: markW, child: Text('ꜜ', style: mark, textAlign: TextAlign.center)));
    }
    final body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (highs.isNotEmpty)
          CustomPaint(
            size: Size(widths.fold<double>(0, (a, b) => a + b) + (n >= 1 ? markW : 0), size * 0.62),
            painter: PitchLinePainter(highs: highs, widths: widths, nucleus: n, markWidth: markW, color: CN.accent),
          ),
        Row(mainAxisSize: MainAxisSize.min, children: cells),
      ],
    );
    return Semantics(label: '${phrase.kana}: ${pitchNameFa(moras.length, n)}', excludeSemantics: true, child: body);
  }
}

/// Draws the high/low line over the morae: high = top, low = bottom, vertical steps between them; after the
/// nucleus the line drops through the ꜜ cell.
class PitchLinePainter extends CustomPainter {
  PitchLinePainter({required this.highs, required this.widths, required this.nucleus, required this.markWidth, required this.color});
  final List<bool> highs;
  final List<double> widths;
  final int nucleus;
  final double markWidth;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.8
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final top = 2.0, bottom = size.height - 2;
    final path = Path();
    var x = 0.0;
    for (var i = 0; i < highs.length; i++) {
      final y = highs[i] ? top : bottom;
      final x0 = x + 2, x1 = x + widths[i] - 2;
      if (i == 0) {
        path.moveTo(x0, y);
      } else {
        path.lineTo(x0, y);
      }
      path.lineTo(x1, y);
      x += widths[i];
      if (nucleus >= 1 && i == nucleus - 1) {
        // the fall: from the high end of the nucleus down across the ꜜ cell
        path.lineTo(x + markWidth / 2, bottom);
        x += markWidth;
      }
    }
    canvas.drawPath(path, paint);
    // small dots on each mora's level
    final dot = Paint()..color = color;
    x = 0;
    for (var i = 0; i < highs.length; i++) {
      canvas.drawCircle(Offset(x + widths[i] / 2, highs[i] ? top : bottom), 1.9, dot);
      x += widths[i] + (nucleus >= 1 && i == nucleus - 1 ? markWidth : 0);
    }
  }

  @override
  bool shouldRepaint(PitchLinePainter old) => old.highs != highs || old.nucleus != nucleus || old.color != color;
}

// ------------------------------------------------------------------------------------------------- switches

class MecariToggles extends StatelessWidget {
  const MecariToggles({super.key, this.credit = true});
  final bool credit;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: MecariPrefs.both,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(spacing: 8, runSpacing: 6, children: [
            FilterChip(
              key: const Key('mecari-toggle-furigana'),
              label: Text(tr('فوریگانا', 'ふりがな')),
              selected: MecariPrefs.furigana.value,
              onSelected: (v) => MecariPrefs.set(showFurigana: v),
            ),
            FilterChip(
              key: const Key('mecari-toggle-pitch'),
              label: Text(tr('آکسان زیر و بمی', '音の高さ（アクセント）')),
              selected: MecariPrefs.pitch.value,
              onSelected: (v) => MecariPrefs.set(showPitch: v),
            ),
          ]),
          if (credit) Padding(padding: const EdgeInsets.only(top: 4), child: Text(loc(kMecariCreditFa), style: TextStyle(fontSize: 11, color: CN.textFaint))),
        ],
      ),
    );
  }
}

/// Ruby + pitch for one known analysis, following the switches (nothing when both are off).
class MecariReading extends StatelessWidget {
  const MecariReading(this.analysis, {super.key, this.jaSize = 18, this.showJapanese = true});
  final MecariAnalysis analysis;
  final double jaSize;

  /// false: only the pitch line (the caller draws the Japanese itself).
  final bool showJapanese;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: MecariPrefs.both,
      builder: (context, _) {
        final f = MecariPrefs.furigana.value && showJapanese && analysis.hasReadings;
        final pt = MecariPrefs.pitch.value;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          if (f) FuriganaText(analysis, size: jaSize) else if (showJapanese) JaText(analysis.text, size: jaSize),
          if (pt)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: MotionGate(animate: (c) => c.animate().fadeIn(duration: 220.ms), child: PitchAccentLine(analysis, size: (jaSize * 0.78).clamp(13.0, 17.0))),
            ),
        ]);
      },
    );
  }
}

// ------------------------------------------------------------------------------------------------- free text

/// Readings and pitch for free text, sentence by sentence, from the on-device engine. Shows nothing invented:
/// a sentence the engine has no answer for is left out, and a missing engine or model is said plainly.
class MecariTextView extends StatefulWidget {
  const MecariTextView(this.text, {super.key, this.device, this.jaSize = 17});
  final String text;
  final MecariDevice? device;
  final double jaSize;
  @override
  State<MecariTextView> createState() => _MecariTextViewState();
}

class _MecariTextViewState extends State<MecariTextView> {
  MecariDevice get _d => widget.device ?? MecariDevice.instance;
  MecariUnavailable? _why;
  bool _loading = true;
  final List<MecariAnalysis> _out = [];
  int _run = 0;

  @override
  void initState() {
    super.initState();
    _d.revision.addListener(_load);
    _load();
  }

  @override
  void didUpdateWidget(MecariTextView old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) _load();
  }

  @override
  void dispose() {
    _d.revision.removeListener(_load);
    _run++;
    super.dispose();
  }

  Future<void> _load() async {
    final run = ++_run;
    setState(() {
      _loading = true;
      _out.clear();
    });
    final why = await _d.unavailable();
    if (!mounted || run != _run) return;
    if (why != null) {
      setState(() {
        _why = why;
        _loading = false;
      });
      return;
    }
    final out = <MecariAnalysis>[];
    for (final para in splitParagraphs(widget.text)) {
      for (final s in splitJapaneseSentences(para)) {
        final a = await Mecari.analyze(s);
        if (!mounted || run != _run) return;
        if (a != null && (a.hasReadings || a.phrases.isNotEmpty)) out.add(a);
      }
    }
    setState(() {
      _why = _d.lastError != null && out.isEmpty ? MecariUnavailable.failed : null;
      _out
        ..clear()
        ..addAll(out);
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Padding(padding: EdgeInsets.all(8), child: Center(child: CNLoader()));
    final why = _why;
    if (why != null) {
      final msg = switch (why) {
        MecariUnavailable.notShipped => trp('موتور خوانش و آکسان (Mecari) در این نسخه‌ی برنامه یا روی این گوشی در دسترس نیست (فقط اندروید arm64).', '読みとアクセントの仕組み（Mecari）は、このアプリかこの端末《たんまつ》では使えません（Android arm64 だけ）。'),
        MecariUnavailable.noModel => tr('برای فوریگانا و آکسانِ متن آزاد، مدل Mecari (${(MecariModelFile.bytes / 1048576).toStringAsFixed(1)} مگابایت) را از «بسته‌های دانلودی» دانلود کنید. بدون آن، اینجا چیزی حدسی نشان داده نمی‌شود.', '自由な文にふりがなとアクセントをつけるには、Mecari のモデル（${(MecariModelFile.bytes / 1048576).toStringAsFixed(1)} MB）を「ダウンロード」から入れてください。入れるまで、ここに推測は出しません。'),
        MecariUnavailable.failed => tr('موتور Mecari اجرا نشد؛ خوانش این متن نشان داده نمی‌شود.', 'Mecari が動きませんでした。この文の読みは出せません。'),
      };
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(msg, key: Key('mecari-unavailable-${why.name}'), style: TextStyle(fontSize: 13, color: CN.textDim)),
        if (why == MecariUnavailable.noModel)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: const Key('mecari-open-packs'),
              onPressed: () => unawaited(GoRouter.maybeOf(context)?.push('/packs')),
              icon: const Icon(Icons.download_rounded),
              label: Text(tr('بسته‌های دانلودی', 'ダウンロード')),
            ),
          ),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const MecariToggles(),
      for (final a in _out) Padding(padding: const EdgeInsets.only(top: 10), child: MecariReading(a, jaSize: widget.jaSize)),
    ]);
  }
}
