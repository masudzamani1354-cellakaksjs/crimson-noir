// Japanese-speaker side: Persian letter WRITING test (twin of the Persian side's kana/kanji writing check).
// The learner hears / reads a letter's name and writes the letter (alone form) with a finger or mouse; the drawing
// gets a score 0–100 for how well its SHAPE matches the letter of the app's Persian font (Vazirmatn outlines from
// fa_course.json). What the score is, said plainly on the screen: it compares shapes only — it does not check
// stroke order (Persian has no official stroke order) or direction.
//
// Score ([traceScore], pure, tested): the drawing is moved and scaled onto the letter's box (size and position do
// not matter), both are put on a 48-cell grid; recall = share of the letter's cells near the ink, precision = share
// of ink near the letter; score = their harmonic mean × 100. ≥ 60 counts as right.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../../audio/voice_service.dart';
import '../../../audio/widgets/speak.dart';
import '../../../core/widgets/bidi_text.dart';
import '../../../core/widgets/cn_widgets.dart';
import '../../../core/widgets/ja_text.dart';
import '../../../core/widgets/ruby_label.dart';
import '../learn_pack.dart';
import '../learn_widgets.dart';
import 'fa_course_screen.dart' show faStyle, jaPage, parseGlyphPath;

const kWritePass = 60;

/// Shape score 0–100 of [ink] (strokes in any coordinates) against the filled outline [glyph] (one or more paths).
int traceScore(List<Path> glyph, List<List<Offset>> ink, {int grid = 48}) {
  final pts = [for (final s in ink) ...s];
  if (glyph.isEmpty || pts.length < 2) return 0;
  var g = glyph.first.getBounds();
  for (final p in glyph.skip(1)) {
    g = g.expandToInclude(p.getBounds());
  }
  if (g.isEmpty) return 0;
  // ink bounds → glyph bounds (uniform scale, centred)
  var minX = pts.first.dx, maxX = minX, minY = pts.first.dy, maxY = minY;
  for (final p in pts) {
    minX = math.min(minX, p.dx);
    maxX = math.max(maxX, p.dx);
    minY = math.min(minY, p.dy);
    maxY = math.max(maxY, p.dy);
  }
  final iw = math.max(maxX - minX, 1e-6), ih = math.max(maxY - minY, 1e-6);
  final s = math.min(g.width / iw, g.height / ih);
  final ox = g.center.dx - (minX + iw / 2) * s, oy = g.center.dy - (minY + ih / 2) * s;
  Offset map(Offset p) => Offset(p.dx * s + ox, p.dy * s + oy);

  final size = math.max(g.width, g.height) * 1.1;
  final cell = size / grid;
  final x0 = g.center.dx - size / 2, y0 = g.center.dy - size / 2;
  final letter = List.generate(grid, (_) => List.filled(grid, false));
  var letterCells = 0;
  for (var y = 0; y < grid; y++) {
    for (var x = 0; x < grid; x++) {
      final c = Offset(x0 + (x + 0.5) * cell, y0 + (y + 0.5) * cell);
      if (glyph.any((p) => p.contains(c))) {
        letter[y][x] = true;
        letterCells++;
      }
    }
  }
  if (letterCells == 0) return 0;
  // ink sampled along each stroke every half cell
  final samples = <(int, int)>[];
  void add(Offset q) {
    final x = ((q.dx - x0) / cell).floor(), y = ((q.dy - y0) / cell).floor();
    samples.add((x, y));
  }

  for (final st in ink) {
    if (st.isEmpty) continue;
    var prev = map(st.first);
    add(prev);
    for (final raw in st.skip(1)) {
      final q = map(raw);
      final n = math.max(1, ((q - prev).distance / (cell / 2)).ceil());
      for (var k = 1; k <= n; k++) {
        add(Offset.lerp(prev, q, k / n)!);
      }
      prev = q;
    }
  }
  // the pen is thin and the letter is a filled shape: ink counts for cells within r (≈ half a stroke width)
  final r = math.max(1, (grid * 0.07).round());
  final inkNear = List.generate(grid, (_) => List.filled(grid, false));
  for (final (x, y) in samples) {
    for (var dy = -r; dy <= r; dy++) {
      for (var dx = -r; dx <= r; dx++) {
        final xx = x + dx, yy = y + dy;
        if (xx >= 0 && yy >= 0 && xx < grid && yy < grid && dx * dx + dy * dy <= r * r) inkNear[yy][xx] = true;
      }
    }
  }
  var covered = 0;
  for (var y = 0; y < grid; y++) {
    for (var x = 0; x < grid; x++) {
      if (letter[y][x] && inkNear[y][x]) covered++;
    }
  }
  bool nearLetter(int x, int y) {
    for (var dy = -r; dy <= r; dy++) {
      for (var dx = -r; dx <= r; dx++) {
        final xx = x + dx, yy = y + dy;
        if (xx >= 0 && yy >= 0 && xx < grid && yy < grid && letter[yy][xx]) return true;
      }
    }
    return false;
  }

  final good = samples.where((e) => nearLetter(e.$1, e.$2)).length;
  final recall = covered / letterCells, precision = good / samples.length;
  if (recall + precision == 0) return 0;
  return (100 * 2 * recall * precision / (recall + precision)).round().clamp(0, 100);
}

class FaWriteQuizScreen extends StatelessWidget {
  const FaWriteQuizScreen({super.key, this.seed});
  final int? seed;
  @override
  Widget build(BuildContext context) => jaPage(
        title: '文字を書くテスト',
        body: PackBuilder(
          revision: LearnPacks.revision,
          load: () => LearnPacks.load('fa_course'),
          builder: (context, pack) => _WriteQuiz(letters: maps(pack['letters']), seed: seed),
        ),
      );
}

class _WriteQuiz extends StatefulWidget {
  const _WriteQuiz({required this.letters, this.seed});
  final List<Map<String, dynamic>> letters;
  final int? seed;
  @override
  State<_WriteQuiz> createState() => _WriteQuizState();
}

class _WriteQuizState extends State<_WriteQuiz> {
  static const _n = 10;
  late List<Map<String, dynamic>> _qs = _pick();
  int _i = 0;
  final _strokes = <List<Offset>>[];
  int? _score;
  bool _hint = false;
  final _scores = <int>[];
  final _hints = <bool>[];

  List<Map<String, dynamic>> _pick() {
    final ls = [...widget.letters]..shuffle(math.Random(widget.seed ?? DateTime.now().millisecondsSinceEpoch));
    return ls.take(_n).toList();
  }

  List<Path> _glyph(Map<String, dynamic> l) => [for (final p in maps(l['strokes'])) parseGlyphPath(p['d'] as String)];

  void _grade() {
    final l = _qs[_i];
    setState(() {
      _score = traceScore(_glyph(l), _strokes);
      _scores.add(_score!);
      _hints.add(_hint);
    });
  }

  void _next() => setState(() {
        _i++;
        _strokes.clear();
        _score = null;
        _hint = false;
      });

  void _restart() => setState(() {
        _qs = _pick();
        _i = 0;
        _strokes.clear();
        _score = null;
        _hint = false;
        _scores.clear();
        _hints.clear();
      });

  @override
  Widget build(BuildContext context) {
    if (_i >= _qs.length) return _result();
    final l = _qs[_i];
    final ok = _score != null && _score! >= kWritePass;
    return ListView(padding: cnPagePadding(context, top: 10), children: [
      CNProgress(value: (_i + (_score != null ? 1 : 0)) / _qs.length, color: CN.primary, backgroundColor: CN.line),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(
          child: RubyLabel('「${l['name_latin']}」の文字《もじ》を、ひとつだけ（単独《たんどく》の形《かたち》で）書《か》いてください。',
              key: const Key('writeq-prompt'), style: JaText.style(size: 17, weight: FontWeight.w800).copyWith(height: 1.5)),
        ),
        SpeakButton(size: 40, tooltip: '名前を聞く', request: () => SpeakRequest(l['name'] as String, lang: 'fa')),
      ]),
      RubyLabel(l['sound'] as String, style: JaText.style(size: 13, color: CN.textDim).copyWith(height: 1.5)),
      const SizedBox(height: 10),
      AspectRatio(
        aspectRatio: 1.3,
        child: Builder(builder: (context) {
          return ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Container(
              key: const Key('writeq-pad'),
              decoration: BoxDecoration(color: CN.surface, border: Border.all(color: _score == null ? CN.line : (ok ? CN.success : CN.error), width: 1.5), borderRadius: BorderRadius.circular(16)),
              child: GestureDetector(
                onPanStart: _score != null ? null : (d) => setState(() => _strokes.add([d.localPosition])),
                onPanUpdate: _score != null ? null : (d) => setState(() => _strokes.last.add(d.localPosition)),
                child: Stack(fit: StackFit.expand, children: [
                  if (_hint || _score != null)
                    CustomPaint(painter: _GlyphPainter(_glyph(l), (_score != null ? CN.success : CN.textFaint).withValues(alpha: _score != null ? 0.28 : 0.22))),
                  CustomPaint(painter: _Ink(_strokes, CN.primary)),
                ]),
              ),
            ),
          );
        }),
      ),
      const SizedBox(height: 8),
      if (_score == null)
        Row(children: [
          TextButton.icon(onPressed: () => setState(_strokes.clear), icon: const Icon(Icons.delete_sweep_rounded), label: Text('けす', style: JaText.style(size: 14))),
          TextButton.icon(
            key: const Key('writeq-hint'),
            onPressed: _hint ? null : () => setState(() => _hint = true),
            icon: const Icon(Icons.lightbulb_outline_rounded),
            label: Text('ヒント', style: JaText.style(size: 14)),
          ),
          const Spacer(),
          FilledButton(
            key: const Key('writeq-grade'),
            onPressed: _strokes.isEmpty ? null : _grade,
            child: RubyLabel('採点《さいてん》', style: JaText.style(size: 15, weight: FontWeight.w700, color: _strokes.isEmpty ? CN.textDim : CN.onPrimary)),
          ),
        ])
      else ...[
        Row(children: [
          Text('${_score!}', key: const Key('writeq-score'), style: TextStyle(fontSize: 40, fontWeight: FontWeight.w900, color: ok ? CN.success : CN.errorText)),
          Text(' / 100', style: TextStyle(fontSize: 16, color: CN.textDim)),
          const SizedBox(width: 12),
          Expanded(
            child: RubyLabel(
              ok ? (_hint ? 'よく書けました（ヒントあり）。' : 'よく書けました！') : 'おしい。うすい緑《みどり》の形《かたち》とくらべてみましょう。',
              style: JaText.style(size: 14, weight: FontWeight.w700).copyWith(height: 1.5),
            ),
          ),
        ]),
        Row(children: [
          Directionality(textDirection: TextDirection.rtl, child: Text(l['ch'] as String, style: faStyle(40, color: CN.primaryText))),
          const SizedBox(width: 10),
          RomanText('${l['name_latin']}', style: TextStyle(fontSize: 15, color: CN.accentText, fontWeight: FontWeight.w700)),
          const Spacer(),
          FilledButton.icon(key: const Key('writeq-next'), onPressed: _next, icon: const Icon(Icons.arrow_forward_rounded), iconAlignment: IconAlignment.end, label: Text('次へ', style: JaText.style(size: 14, weight: FontWeight.w700, color: CN.onPrimary))),
        ]),
      ],
      const SizedBox(height: 10),
      GoldNote(text: '点数《てんすう》は、書いた形をアプリのペルシア文字《もじ》のフォントの形とくらべたものです（大きさや位置《いち》は関係《かんけい》ありません）。書《か》き順《じゅん》や線《せん》の向《む》きは見ていません。$kWritePass点《てん》以上《いじょう》で正解《せいかい》です。'),
    ]);
  }

  Widget _result() {
    final right = _scores.where((s) => s >= kWritePass).length;
    final avg = _scores.isEmpty ? 0 : (_scores.reduce((a, b) => a + b) / _scores.length).round();
    return ListView(padding: cnPagePadding(context, top: 20), children: [
      Center(child: Text('$right / ${_scores.length}', key: const Key('writeq-total'), style: TextStyle(fontSize: 44, fontWeight: FontWeight.w900, color: CN.primaryText))),
      Center(child: RubyLabel('平均《へいきん》 $avg点・ヒント ${_hints.where((h) => h).length}回', style: JaText.style(size: 15, color: CN.textDim))),
      const SizedBox(height: 14),
      Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
        for (final (k, l) in _qs.indexed)
          if (k < _scores.length)
            TagChip('${l['ch']}  ${_scores[k]}', color: _scores[k] >= kWritePass ? CN.success : CN.error),
      ]),
      const SizedBox(height: 16),
      Center(child: FilledButton.icon(key: const Key('writeq-again'), onPressed: _restart, icon: const Icon(Icons.replay_rounded), label: Text('もう一度', style: JaText.style(size: 14, weight: FontWeight.w700, color: CN.onPrimary)))),
    ]);
  }
}

class _GlyphPainter extends CustomPainter {
  _GlyphPainter(this.paths, this.color);
  final List<Path> paths;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    if (paths.isEmpty) return;
    var b = paths.first.getBounds();
    for (final p in paths.skip(1)) {
      b = b.expandToInclude(p.getBounds());
    }
    final s = math.min(size.width * 0.8 / b.width, size.height * 0.8 / b.height);
    canvas.translate(size.width / 2 - b.center.dx * s, size.height / 2 - b.center.dy * s);
    canvas.scale(s);
    final paint = Paint()..color = color;
    for (final p in paths) {
      canvas.drawPath(p, paint);
    }
  }

  @override
  bool shouldRepaint(_GlyphPainter o) => o.color != color || o.paths != paths;
}

class _Ink extends CustomPainter {
  _Ink(this.strokes, this.c);
  final List<List<Offset>> strokes;
  final Color c;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = c
      ..strokeWidth = 9
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    for (final s in strokes) {
      if (s.length == 1) {
        canvas.drawPoints(ui.PointMode.points, s, p);
      } else {
        canvas.drawPath(Path()..addPolygon(s, false), p);
      }
    }
  }

  @override
  bool shouldRepaint(_Ink o) => true;
}
