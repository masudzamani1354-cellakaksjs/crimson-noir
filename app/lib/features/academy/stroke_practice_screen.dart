import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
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
  WritingLevel _level = WritingLevel.normal;
  final _canvasKey = GlobalKey();
  final _pick = TextEditingController();
  Size _canvas = Size.zero;

  String? get _char => _queue.isEmpty ? null : _queue[_idx];

  @override
  void initState() {
    super.initState();
    _setTarget(widget.initial);
    SharedPreferences.getInstance().then((p) {
      final i = p.getInt('writing_level');
      if (i != null && i >= 0 && i < WritingLevel.values.length && mounted) setState(() => _level = WritingLevel.values[i]);
    });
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

  /// Android 10+: the canvas is excluded from the system back/home gestures (MainActivity.kt).
  static const _gestures = MethodChannel('crimson_noir/gestures');
  Rect? _lastExcl;
  void _excludeGestures() {
    final box = _canvasKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || !mounted) return;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final o = box.localToGlobal(Offset.zero) * dpr;
    final r = Rect.fromLTWH(o.dx, o.dy, box.size.width * dpr, box.size.height * dpr);
    if (r == _lastExcl) return;
    _lastExcl = r;
    _gestures.invokeMethod<void>('setExclusion', [
      [r.left.round(), r.top.round(), r.right.round(), r.bottom.round()],
    ]).catchError((_) {});
  }

  @override
  void deactivate() {
    _gestures.invokeMethod<void>('setExclusion', const []).catchError((_) {});
    super.deactivate();
  }

  void _check(StrokeTemplate t) {
    if (_strokes.isEmpty) return;
    final k = _canvas.width / kvgSize;
    // user strokes in KanjiVG space (canvas scaled); compareStrokes also aligns bounds
    final user = [for (final s in _strokes) s.map((p) => p / k).toList()];
    final r = compareStrokes(t.polylines, user, level: _level);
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
    final complete = _strokes.length >= t.strokes.length;
    return LayoutBuilder(
      builder: (context, box) {
        // The canvas must leave room for the header, the controls right under it and the bottom
        // insets (system bar + floating nav bar), so the buttons are always on screen.
        final gest = MediaQuery.systemGestureInsetsOf(context);
        final bottom = cnBottomInset(context) + math.max(gest.bottom, 0) + 12;
        WidgetsBinding.instance.addPostFrameCallback((_) => _excludeGestures());
        final byHeight = box.maxHeight.isFinite ? box.maxHeight - bottom - 270 - (_queue.length > 1 ? 48 : 0) : 420.0;
        final side = math.max(200.0, math.min(math.min(box.maxWidth - 32 - gest.left - gest.right, 420.0), byHeight - 20));
        _canvas = Size(side, side);
        return ListView(
          padding: EdgeInsets.fromLTRB(16, 4, 16, bottom),
          children: [
            Row(
              children: [
                // the character being written glows in the karaoke yellow (same as audio highlighting)
                Text.rich(
                  key: const Key('practice-current'),
                  TextSpan(children: [
                    for (var j = 0; j < _queue.length; j++)
                      TextSpan(
                        text: _queue[j],
                        style: j == _idx
                            ? JaText.style(size: 30, weight: FontWeight.w700, color: CN.obsidian).copyWith(background: Paint()..color = const Color(0xFFFFF01F))
                            : JaText.style(size: 30, weight: FontWeight.w700),
                      ),
                  ]),
                  textDirection: TextDirection.ltr,
                ),
                const SizedBox(width: 10),
                if (isKana(_queue.join()))
                  Flexible(
                    child: Text(
                      kanaRomaji(_queue.join()),
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                  ),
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
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilterChip(
                  label: const Text('الگوی کم‌رنگ'),
                  selected: _ghost,
                  selectedColor: CN.crimson.withValues(alpha: 0.35),
                  onSelected: (v) => setState(() => _ghost = v),
                ),
                for (final l in WritingLevel.values)
                  ChoiceChip(
                    key: Key('level-${l.name}'),
                    label: Text(LevelParams.of(l).fa),
                    selected: _level == l,
                    selectedColor: CN.crimson,
                    onSelected: (_) {
                      setState(() {
                        _level = l;
                        _report = null;
                      });
                      SharedPreferences.getInstance().then((p) => p.setInt('writing_level', l.index));
                    },
                  ),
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
            const SizedBox(height: 6),
            Center(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                child: Text(
                  r != null
                      ? 'خط‌های قرمزِ چشمک‌زن نقاط ضعف هستند'
                      : complete
                      ? 'همهٔ ${faDigits(t.strokes.length)} خط کشیده شد؛ «بررسی» را بزنید'
                      : 'خط ${faDigits(_strokes.length + 1)} از ${faDigits(t.strokes.length)} را بکشید',
                  key: ValueKey('hint-${_strokes.length}-${r != null}'),
                  style: TextStyle(fontSize: 12.5, color: complete && r == null ? CN.gold : CN.pearlDim),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Center(
              child: SizedBox.square(
                key: _canvasKey,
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
            const SizedBox(height: 10),
            // Controls right under the canvas: always reachable, 48dp+ targets.
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    key: const Key('practice-undo'),
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 60)),
                    onPressed: _strokes.isEmpty || r != null
                        ? null
                        : () {
                            Haptics.tap();
                            setState(() => _strokes = _strokes.sublist(0, _strokes.length - 1));
                          },
                    icon: const Icon(Icons.undo_rounded),
                    label: const FittedBox(fit: BoxFit.scaleDown, child: Text('برگشت')),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    key: const Key('practice-clear'),
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 60)),
                    onPressed: _strokes.isEmpty && r == null ? null : () => setState(_reset),
                    icon: const Icon(Icons.restart_alt_rounded),
                    label: FittedBox(fit: BoxFit.scaleDown, child: Text(r == null ? 'پاک کردن' : 'دوباره')),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: _CheckButton(
                    highlight: complete && r == null,
                    onPressed: _strokes.isEmpty || r != null ? null : () => _check(t),
                  ),
                ),
              ],
            ),
            if (r != null) ...[
              const SizedBox(height: 16),
              _ReportCard(report: r),
              if (_queue.length > 1 && _idx < _queue.length - 1) ...[
                const SizedBox(height: 10),
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 60)),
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
      padding: cnPagePadding(context, top: 8),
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

/// The "check" button; it glows and breathes once every stroke has been drawn.
class _CheckButton extends StatelessWidget {
  const _CheckButton({required this.highlight, required this.onPressed});
  final bool highlight;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    Widget b = FilledButton.icon(
      key: const Key('practice-check'),
      style: FilledButton.styleFrom(minimumSize: const Size(0, 60)),
      onPressed: onPressed,
      icon: const Icon(Icons.fact_check_rounded),
      label: const FittedBox(fit: BoxFit.scaleDown, child: Text('بررسی')),
    );
    if (highlight) {
      b = DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          boxShadow: [BoxShadow(color: CN.crimson.withValues(alpha: 0.45), blurRadius: 18)],
        ),
        child: b,
      ).animate(onPlay: (c) => c.repeat(reverse: true)).scaleXY(begin: 1, end: 1.04, duration: 700.ms, curve: Curves.easeInOut);
    }
    return b;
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
