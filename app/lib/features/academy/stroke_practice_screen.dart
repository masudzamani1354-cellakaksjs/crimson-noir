import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../app/theme.dart';
import '../../core/services.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import '../../romaji/kana_hepburn.dart';
import '../dictionary/dict_db.dart';
import '../dictionary/dict_widgets.dart';
import '../dictionary/user_store.dart';
import 'kana_data.dart';
import 'stroke_engine.dart';
import 'stroke_widgets.dart';

/// Finger practice against KanjiVG templates, with a Persian report of weak points.
class StrokePracticeScreen extends StatelessWidget {
  const StrokePracticeScreen({super.key, this.character});
  final String? character;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('تمرین نگارش')),
      body: DictGate(
        builder: (context, db, user) => _Practice(initial: character, db: db, user: user),
      ),
    );
  }
}

class _Practice extends StatefulWidget {
  const _Practice({required this.initial, required this.db, required this.user});
  final String? initial;
  final DictDb db;
  final UserStore user;
  @override
  State<_Practice> createState() => _PracticeState();
}

class _PracticeState extends State<_Practice> {
  late List<String> _queue; // characters of the current item (yōon = 2)
  int _idx = 0;
  List<List<Offset>> _strokes = [];
  StrokeReport? _report;
  bool _ghost = true;
  bool _showDemo = false;
  final _pick = TextEditingController();
  Size _canvas = Size.zero;

  String? get _char => _queue.isEmpty ? null : _queue[_idx];

  @override
  void initState() {
    super.initState();
    _setTarget(widget.initial);
  }

  @override
  void dispose() {
    _pick.dispose();
    super.dispose();
  }

  void _setTarget(String? s) {
    final chars = (s ?? '').runes.map(String.fromCharCode).where((c) => c.trim().isNotEmpty).toList();
    _queue = chars;
    _idx = 0;
    _reset();
  }

  void _reset() {
    _strokes = [];
    _report = null;
  }

  void _check(StrokeTemplate t) {
    if (_strokes.isEmpty) return;
    final k = _canvas.width / kvgSize;
    // user strokes in KanjiVG space (canvas scaled); compareStrokes also aligns bounds
    final user = [for (final s in _strokes) s.map((p) => p / k).toList()];
    final r = compareStrokes(t.polylines, user);
    setState(() => _report = r);
    widget.user.logPractice(_queue.join(), r.score);
    if (r.score >= 80) {
      Haptics.medium();
    } else {
      Haptics.light();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ch = _char;
    if (ch == null) return _picker();
    final t = StrokeTemplate.of(ch);
    if (t == null) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            WarnNote(text: 'برای «$ch» دادهٔ ترتیب خطوط در KanjiVG نیست، پس تمرین و مقایسه ممکن نیست.'),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: () => setState(() => _setTarget(null)), child: const Text('انتخاب نویسهٔ دیگر')),
          ],
        ),
      );
    }
    final r = _report;
    return LayoutBuilder(
      builder: (context, box) {
        final side = math.min(box.maxWidth - 32, 420.0);
        _canvas = Size(side, side);
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
          children: [
            Row(
              children: [
                Text(_queue.join(), style: JaText.style(size: 34, weight: FontWeight.w700)),
                const SizedBox(width: 10),
                if (isKana(_queue.join()))
                  Text(kanaRomaji(_queue.join()), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                const Spacer(),
                Text('${faDigits(t.strokes.length)} خط', style: TextStyle(color: CN.pearlDim)),
                IconButton(
                  tooltip: 'نویسهٔ دیگر',
                  icon: const Icon(Icons.swap_horiz_rounded),
                  onPressed: () => setState(() => _setTarget(null)),
                ),
              ],
            ),
            if (_queue.length > 1)
              Wrap(
                spacing: 8,
                children: [
                  for (var j = 0; j < _queue.length; j++)
                    ChoiceChip(
                      label: Text(_queue[j], style: JaText.style(size: 16)),
                      selected: j == _idx,
                      selectedColor: CN.crimson,
                      onSelected: (_) => setState(() {
                        _idx = j;
                        _reset();
                      }),
                    ),
                ],
              ),
            const SizedBox(height: 6),
            Row(
              children: [
                FilterChip(
                  label: const Text('الگوی کم‌رنگ'),
                  selected: _ghost,
                  selectedColor: CN.crimson.withValues(alpha: 0.35),
                  onSelected: (v) => setState(() => _ghost = v),
                ),
                const SizedBox(width: 8),
                FilterChip(
                  label: const Text('نمایش ترتیب'),
                  selected: _showDemo,
                  selectedColor: CN.gold.withValues(alpha: 0.35),
                  onSelected: (v) => setState(() => _showDemo = v),
                ),
              ],
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 350),
              curve: Curves.easeOutCubic,
              child: _showDemo
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Center(
                        child: StrokeOrderPlayer(key: ValueKey('demo-$ch'), template: t, size: math.min(220, side * 0.6)),
                      ),
                    )
                  : const SizedBox(width: double.infinity),
            ),
            const SizedBox(height: 8),
            Center(
              child: SizedBox.square(
                dimension: side,
                child: PracticeCanvas(
                  key: ValueKey('canvas-$ch'),
                  template: t,
                  strokes: _strokes,
                  showGhost: _ghost,
                  report: r,
                  enabled: r == null,
                  onChanged: (s) {
                    Haptics.tap();
                    setState(() => _strokes = s);
                  },
                ),
              ),
            ),
            const SizedBox(height: 8),
            Center(
              child: Text(
                r == null
                    ? 'خط ${faDigits(math.min(_strokes.length + 1, t.strokes.length))} از ${faDigits(t.strokes.length)} را بکشید'
                    : 'خط‌های قرمزِ چشمک‌زن نقاط ضعف هستند',
                style: TextStyle(fontSize: 12.5, color: CN.pearlDim),
              ),
            ),
            const SizedBox(height: 10),
            Directionality(
              textDirection: TextDirection.ltr,
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _strokes.isEmpty || r != null
                        ? null
                        : () => setState(() => _strokes = _strokes.sublist(0, _strokes.length - 1)),
                    icon: const Icon(Icons.undo_rounded),
                    label: const Text('برگشت'),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: _strokes.isEmpty && r == null ? null : () => setState(_reset),
                    icon: const Icon(Icons.restart_alt_rounded),
                    label: Text(r == null ? 'پاک کردن' : 'دوباره'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: _strokes.isEmpty || r != null ? null : () => _check(t),
                    icon: const Icon(Icons.fact_check_rounded),
                    label: const Text('بررسی'),
                  ),
                ],
              ),
            ),
            if (r != null) ...[
              const SizedBox(height: 16),
              _ReportCard(report: r),
              if (_queue.length > 1 && _idx < _queue.length - 1) ...[
                const SizedBox(height: 10),
                FilledButton(
                  onPressed: () => setState(() {
                    _idx++;
                    _reset();
                  }),
                  child: Text('نویسهٔ بعدی: ${_queue[_idx + 1]}'),
                ),
              ],
            ],
          ],
        );
      },
    );
  }

  Widget _picker() {
    final groups = <(String, List<String>)>[
      (
        'هیراگانا',
        [
          for (final r in kanaSections.first.rows)
            for (final c in r) ?c,
        ],
      ),
      (
        'کاتاکانا',
        [
          for (final r in kanaSections.first.rows)
            for (final c in r)
              if (c != null) toKatakana(c),
        ],
      ),
      ('کانجی N5', [for (final k in widget.db.kanjiByJlpt(5, limit: 80)) k.literal]),
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
      children: [
        TextField(
          controller: _pick,
          style: JaText.style(size: 20),
          decoration: InputDecoration(
            hintText: 'یک حرف یا کانجی بنویسید (مثلاً 書)',
            suffixIcon: IconButton(icon: const Icon(Icons.arrow_back_rounded), onPressed: () => setState(() => _setTarget(_pick.text))),
          ),
          onSubmitted: (v) => setState(() => _setTarget(v)),
        ),
        const SizedBox(height: 14),
        for (final (title, chars) in groups) ...[
          Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w800, color: CN.crimson),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (var i = 0; i < chars.length; i++)
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => setState(() => _setTarget(chars[i])),
                  child: Container(
                    width: 46,
                    height: 46,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: CN.graphite,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: CN.line),
                    ),
                    child: Text(chars[i], style: JaText.style(size: 22)),
                  ),
                ).animate(delay: (8 * (i % 50)).ms).fadeIn(duration: 200.ms),
            ],
          ),
          const SizedBox(height: 16),
        ],
      ],
    );
  }
}

class _ReportCard extends StatelessWidget {
  const _ReportCard({required this.report});
  final StrokeReport report;

  @override
  Widget build(BuildContext context) {
    final r = report;
    final color = r.score >= 80 ? CN.gold : (r.score >= 50 ? CN.pearl : CN.crimson);
    Widget check(String label, bool ok) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(ok ? Icons.check_circle_rounded : Icons.cancel_rounded, size: 18, color: ok ? CN.gold : CN.crimson),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
      ],
    );
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: CN.card(glow: color, border: color.withValues(alpha: 0.35)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: r.score / 100),
                duration: const Duration(milliseconds: 1100),
                curve: Curves.easeOutCubic,
                builder: (context, v, _) => SizedBox.square(
                  dimension: 76,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      CircularProgressIndicator(value: v, strokeWidth: 7, color: color, backgroundColor: CN.obsidian),
                      Text(
                        faDigits((v * 100).round()),
                        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: color),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      r.score >= 80 ? 'عالی نوشتید!' : (r.score >= 50 ? 'خوب است؛ چند نکته:' : 'دوباره تمرین کنید:'),
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 12,
                      runSpacing: 6,
                      children: [
                        check('تعداد', r.countOk),
                        check('ترتیب', r.orderOk),
                        check('جهت', r.directionOk),
                        check('شکل', r.shapeOk),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          for (final (i, line) in r.explainFa().indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(r.weak.isEmpty && r.countOk ? Icons.auto_awesome_rounded : Icons.arrow_left_rounded, size: 18, color: color),
                  const SizedBox(width: 4),
                  Expanded(child: Text(line, style: const TextStyle(fontSize: 14, height: 1.6))),
                ],
              ),
            ).animate(delay: (120 * i).ms).fadeIn(duration: 300.ms).slideX(begin: 0.05, end: 0),
        ],
      ),
    ).animate().fadeIn(duration: 350.ms).slideY(begin: 0.1, end: 0, curve: Curves.easeOutCubic);
  }
}
