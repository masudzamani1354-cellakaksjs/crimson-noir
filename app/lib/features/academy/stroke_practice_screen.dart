import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../app/theme.dart';
import '../../audio/widgets/voice_picker.dart';
import '../../core/services.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import '../../romaji/kana_hepburn.dart';
import '../dictionary/dict_db.dart';
import '../dictionary/dict_widgets.dart';
import '../dictionary/user_store.dart';
import 'kana_data.dart';
import 'pronounce.dart';
import 'stroke_engine.dart';
import 'stroke_widgets.dart';

/// Finger practice against KanjiVG templates, with a Persian report of weak points.
class StrokePracticeScreen extends StatelessWidget {
  const StrokePracticeScreen({super.key, this.character});
  final String? character;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('تمرین نگارش'), actions: const [VoiceMenuButton()]),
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
    _noticeTimer?.cancel();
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
    _notice = null;
  }

  /// Android 10+: the canvas is excluded from the system back/home gestures (MainActivity.kt).
  static const _gestures = MethodChannel('crimson_noir/gestures');
  Rect? _lastExcl;
  bool _exclSet = false;
  bool _onScreen = true; // read in build (TickerMode + route), so a tab switch or a pushed page rebuilds
  void _excludeGestures() {
    if (!mounted) return;
    final box = _canvasKey.currentContext?.findRenderObject() as RenderBox?;
    // Only while the canvas takes strokes and this page is the one on screen: a page kept alive in
    // another tab (indexed stack) or under a pushed route must not keep the back gesture blocked.
    final visible = _onScreen && _report == null;
    if (box == null || !box.hasSize || !box.attached || !visible) {
      _clearExclusion();
      return;
    }
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final o = box.localToGlobal(Offset.zero) * dpr;
    final r = Rect.fromLTWH(o.dx, o.dy, box.size.width * dpr, box.size.height * dpr);
    if (_exclSet && r == _lastExcl) return;
    _lastExcl = r;
    _exclSet = true;
    _gestures.invokeMethod<void>('setExclusion', [
      [r.left.round(), r.top.round(), r.right.round(), r.bottom.round()],
    ]).catchError((_) {});
  }

  void _clearExclusion() {
    if (!_exclSet) return;
    _exclSet = false;
    _lastExcl = null;
    _gestures.invokeMethod<void>('setExclusion', const []).catchError((_) {});
  }

  @override
  void deactivate() {
    _clearExclusion();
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

  /// What is spoken for the current item: kana → its sound; a kanji → its first dictionary reading (none = null).
  (String?, String?) _sound() {
    final item = _queue.join();
    if (isKana(item)) {
      final k = kanaSound(item);
      return (k.speak, k.clipId);
    }
    final ch = _char;
    final k = ch == null ? null : widget.db.kanji(ch);
    if (k == null) return (null, null);
    final r = [...k.kunyomi, ...k.onyomi].map(speakableReading).where((x) => x.isNotEmpty).firstOrNull;
    return (r, null);
  }

  Widget _pronunciation() {
    final item = _queue.join();
    if (isKana(item)) return KanaSoundRow(key: const Key('practice-sound'), kana: item);
    final ch = _char;
    final k = ch == null ? null : widget.db.kanji(ch);
    if (k == null) return const SizedBox.shrink();
    final readings = [
      for (final r in k.onyomi) (r, true),
      for (final r in k.kunyomi) (r, false),
    ].take(4).toList();
    if (readings.isEmpty) {
      return Text('برای این کانجی خوانشی در KANJIDIC2 نیست.', style: TextStyle(fontSize: 12, color: CN.textDim));
    }
    return SizedBox(
      key: const Key('practice-sound'),
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final (r, on) in readings)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: ActionChip(
                key: Key('practice-reading-$r'),
                avatar: Icon(Icons.volume_up_rounded, size: 18, color: CN.audio),
                label: Text('$r  ${readingToHepburn(speakableReading(r)) ?? ''}', style: JaText.style(size: 14)),
                tooltip: on ? 'اون‌یومی' : 'کون‌یومی',
                onPressed: () => playJapanese(context, speakableReading(r)),
              ),
            ),
        ],
      ),
    );
  }

  /// Short feedback shown in the hint line when a button is pressed while it has nothing to do, so a
  /// press is never silently ignored ("nothing to undo", "draw first", …).
  String? _notice;
  Timer? _noticeTimer;
  void _say(String msg) {
    Haptics.light();
    _noticeTimer?.cancel();
    setState(() => _notice = msg);
    _noticeTimer = Timer(const Duration(milliseconds: 2600), () {
      if (mounted) setState(() => _notice = null);
    });
  }

  void _undo() {
    if (_report != null) {
      // after a check, undo takes back the last stroke and re-opens the canvas to fix it
      Haptics.tap();
      setState(() {
        _report = null;
        if (_strokes.isNotEmpty) _strokes = _strokes.sublist(0, _strokes.length - 1);
      });
      return;
    }
    if (_strokes.isEmpty) return _say('هنوز خطی نکشیده‌اید که برگردانده شود.');
    Haptics.tap();
    setState(() => _strokes = _strokes.sublist(0, _strokes.length - 1));
  }

  void _clear() {
    if (_strokes.isEmpty && _report == null) return _say('صفحه خالی است؛ خط‌ها را بکشید.');
    Haptics.tap();
    setState(_reset);
  }

  void _onCheck(StrokeTemplate t) {
    if (_strokes.isEmpty) return _say('اول خط‌ها را روی صفحه بکشید، بعد «بررسی» را بزنید.');
    _check(t);
  }

  Future<void> _showOrder(StrokeTemplate t, String ch) async {
    Haptics.tap();
    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: CN.surface,
        insetPadding: const EdgeInsets.all(20),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              StrokeOrderPlayer(key: ValueKey('demo-$ch'), template: t, size: math.min(240, MediaQuery.sizeOf(ctx).width - 100)),
              TextButton(key: const Key('practice-demo-close'), onPressed: () => Navigator.of(ctx).pop(), child: const Text('بستن')),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ch = _char;
    if (ch == null) return _picker();
    final t = StrokeTemplate.of(ch);
    if (t == null) {
      return ListView(
        padding: cnPagePadding(context, start: 20, end: 20, top: 20),
        children: [
          WarnNote(text: 'برای «$ch» دادهٔ ترتیب خطوط در KanjiVG نیست، پس تمرین و مقایسه ممکن نیست.'),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: () => setState(() => _setTarget(null)), child: const Text('انتخاب نویسهٔ دیگر')),
        ],
      );
    }
    final r = _report;
    final complete = _strokes.length >= t.strokes.length;
    // Fixed layout (no page scroll while drawing): header and options on top, the canvas takes the
    // space that is really left, and the controls are pinned above the system navigation/gesture bar
    // and the app's floating nav bar. Nothing can end up behind a bar, whatever the font size, chip
    // wrapping or phone height.
    final gest = MediaQuery.systemGestureInsetsOf(context);
    final sys = systemBottomInset(context);
    final bottom = cnBottomInset(context, extra: 10 + math.max(0.0, gest.bottom - sys));
    final hint = _notice ??
        (r != null
            ? 'خط‌های قرمزِ چشمک‌زن نقاط ضعف هستند'
            : complete
            ? 'همهٔ ${faDigits(t.strokes.length)} خط کشیده شد؛ «بررسی» را بزنید'
            : 'خط ${faDigits(_strokes.length + 1)} از ${faDigits(t.strokes.length)} را بکشید');
    _onScreen = TickerMode.valuesOf(context).enabled && (ModalRoute.of(context)?.isCurrent ?? true);
    WidgetsBinding.instance.addPostFrameCallback((_) => _excludeGestures());
    // The reading row (romaji + «تلفظ» + its own play button) shows when the screen is tall enough; then the
    // header leaves out its romaji (and, for kana, its play button) so the same romaji/play is not shown twice.
    final showSoundRow = MediaQuery.sizeOf(context).height >= 720;
    final kanaItem = isKana(_queue.join());
    return Padding(
      padding: EdgeInsets.fromLTRB(16 + gest.left, 4, 16 + gest.right, bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              // the character being written glows in the karaoke yellow (same as audio highlighting)
              Flexible(
                child: Text.rich(
                  key: const Key('practice-current'),
                  TextSpan(children: [
                    for (var j = 0; j < _queue.length; j++)
                      TextSpan(
                        text: _queue[j],
                        style: j == _idx
                            ? JaText.style(size: 30, weight: FontWeight.w700, color: CN.onAccent).copyWith(background: Paint()..color = CN.accent)
                            : JaText.style(size: 30, weight: FontWeight.w700),
                      ),
                  ]),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textDirection: TextDirection.ltr,
                ),
              ),
              const SizedBox(width: 10),
              if (kanaItem && !showSoundRow)
                Flexible(
                  child: Text(
                    kanaRomaji(_queue.join()),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                ),
              // the item's sound is always one tap away, even on small phones where the reading row is hidden
              if (!(kanaItem && showSoundRow))
                PronounceButton(key: const Key('practice-play'), text: _sound().$1 ?? '', clipId: _sound().$2, size: 40),
              const Spacer(),
              Text('${faDigits(t.strokes.length)} خط', style: TextStyle(color: CN.textDim)),
              IconButton(
                key: const Key('practice-swap'),
                tooltip: 'نویسهٔ دیگر',
                icon: const Icon(Icons.swap_horiz_rounded),
                onPressed: () => setState(() => _setTarget(null)),
              ),
            ],
          ),
          // romaji + Persian letters + every KANJIDIC2 reading, when the screen has room (the canvas comes first)
          if (showSoundRow) _pronunciation(),
          if (_queue.length > 1)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (var j = 0; j < _queue.length; j++)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: ChoiceChip(
                        key: Key('practice-item-$j'),
                        label: Text(_queue[j], style: JaText.style(size: 16)),
                        selected: j == _idx,
                        selectedColor: CN.primary,
                        onSelected: (_) => setState(() {
                          _idx = j;
                          _reset();
                        }),
                      ),
                    ),
                ],
              ),
            ),
          // one row of options; it scrolls sideways instead of wrapping, so its height is fixed
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                FilterChip(
                  key: const Key('practice-ghost'),
                  label: const Text('الگوی کم‌رنگ'),
                  selected: _ghost,
                  selectedColor: CN.primary.withValues(alpha: 0.35),
                  onSelected: (v) => setState(() => _ghost = v),
                ),
                for (final l in WritingLevel.values)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(start: 8),
                    child: ChoiceChip(
                      key: Key('level-${l.name}'),
                      label: Text(LevelParams.of(l).fa),
                      selected: _level == l,
                      selectedColor: CN.primary,
                      onSelected: (_) {
                        setState(() {
                          _level = l;
                          _report = null;
                        });
                        SharedPreferences.getInstance().then((p) => p.setInt('writing_level', l.index));
                      },
                    ),
                  ),
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 8),
                  child: ActionChip(
                    key: const Key('practice-demo'),
                    avatar: Icon(Icons.play_circle_outline_rounded, size: 18, color: CN.accent),
                    label: const Text('نمایش ترتیب'),
                    onPressed: () => _showOrder(t, ch),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          SizedBox(
            height: 22,
            child: Center(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                child: Text(
                  hint,
                  key: ValueKey('hint-$hint'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: _notice != null || (complete && r == null) ? CN.accent : CN.textDim),
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                final fit = math.max(120.0, math.min(math.min(box.maxWidth, box.maxHeight), 460.0));
                // the canvas keeps its size while a report is shown (the strokes are in its pixels)
                final side = r != null && _canvas.width > 0 ? _canvas.width : fit;
                if (_canvas.width > 0 && side != _canvas.width && _strokes.isNotEmpty) {
                  final k = side / _canvas.width; // the space changed (rotation, split screen): keep the ink
                  _strokes = [for (final s in _strokes) s.map((p) => p * k).toList()];
                }
                _canvas = Size(side, side);
                final canvas = Center(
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
                );
                if (r == null) return canvas;
                // with a report the canvas is shown smaller (scaled, the ink keeps its pixels) so the
                // result is visible without scrolling
                final small = math.min(side, math.max(140.0, box.maxHeight * 0.42));
                return ListView(
                  key: const Key('practice-report-scroll'),
                  padding: EdgeInsets.zero,
                  children: [
                    Center(
                      child: SizedBox.square(
                        dimension: small,
                        child: FittedBox(child: SizedBox.square(dimension: side, child: canvas)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    _ReportCard(report: r),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 10),
          // Controls pinned under the canvas, above every bar: 60 dp targets that always respond.
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('practice-undo'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 60), padding: const EdgeInsets.symmetric(horizontal: 6)),
                  onPressed: _undo,
                  icon: const Icon(Icons.undo_rounded),
                  label: const FittedBox(fit: BoxFit.scaleDown, child: Text('برگشت')),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('practice-clear'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 60), padding: const EdgeInsets.symmetric(horizontal: 6)),
                  onPressed: _clear,
                  icon: const Icon(Icons.restart_alt_rounded),
                  label: FittedBox(fit: BoxFit.scaleDown, child: Text(r == null ? 'پاک کردن' : 'دوباره')),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: r != null && _queue.length > 1 && _idx < _queue.length - 1
                    ? FilledButton(
                        key: const Key('practice-next'),
                        style: FilledButton.styleFrom(minimumSize: const Size(0, 60)),
                        onPressed: () => setState(() {
                          _idx++;
                          _reset();
                        }),
                        child: FittedBox(fit: BoxFit.scaleDown, child: Text('نویسهٔ بعدی: ${_queue[_idx + 1]}')),
                      )
                    : _CheckButton(
                        highlight: complete && r == null,
                        onPressed: r != null ? () => _say('نتیجه پایین صفحه است؛ برای تلاش دوباره «دوباره» را بزنید.') : () => _onCheck(t),
                      ),
              ),
            ],
          ),
        ],
      ),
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
            style: TextStyle(fontWeight: FontWeight.w800, color: CN.primaryText),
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
                      color: CN.surface,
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
          boxShadow: [BoxShadow(color: CN.primary.withValues(alpha: 0.45), blurRadius: 18)],
        ),
        child: b,
      ).animate(onPlay: (c) => loopFew(c, reverse: true)).scaleXY(begin: 1, end: 1.04, duration: 700.ms, curve: Curves.easeInOut).isolated();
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
    final color = r.score >= 80 ? CN.accent : (r.score >= 50 ? CN.text : CN.primary);
    Widget check(String label, bool ok) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(ok ? Icons.check_circle_rounded : Icons.cancel_rounded, size: 18, color: ok ? CN.accent : CN.primary),
        const SizedBox(width: 4),
        Flexible(child: Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700))),
      ],
    );
    final card = Container(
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
                      CircularProgressIndicator(value: v, strokeWidth: 7, color: color, backgroundColor: CN.bg),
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
                      r.score >= 80 && r.passed ? 'عالی نوشتید!' : (r.passed ? 'قبول؛ چند نکته:' : (r.score >= 50 ? 'خوب است؛ چند نکته:' : 'دوباره تمرین کنید:')),
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      r.passed ? 'در سطح «${LevelParams.of(r.level).fa}» قبول شد' : 'در سطح «${LevelParams.of(r.level).fa}» قبول نشد',
                      key: const Key('practice-verdict'),
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: r.passed ? CN.accent : CN.primary),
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
                        check('جا و اندازه', !r.perStroke.any((f) => f.issues.contains(StrokeIssue.length) || f.issues.contains(StrokeIssue.start))),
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
    // success: the card springs with a gold sheen and a burst of sparks; failure: a short shake
    return MotionGate(
      animate: (w) => r.passed
          ? Stack(
              clipBehavior: Clip.none,
              children: [
                w
                    .animate()
                    .scaleXY(begin: 0.92, end: 1, duration: 650.ms, curve: Curves.elasticOut)
                    .then(delay: 80.ms)
                    .shimmer(duration: 900.ms, colors: [Colors.transparent, CN.accent.withValues(alpha: 0.35), Colors.transparent]),
                const Positioned(top: -10, left: 0, right: 0, height: 120, child: IgnorePointer(child: _SparkBurst())),
              ],
            )
          : w.animate(delay: 150.ms).shakeX(duration: 480.ms, hz: 5, amount: 7),
      child: card,
    );
  }
}

/// One-shot burst of gold and crimson sparks (shown once when a stroke check passes).
class _SparkBurst extends StatefulWidget {
  const _SparkBurst();
  @override
  State<_SparkBurst> createState() => _SparkBurstState();
}

class _SparkBurstState extends State<_SparkBurst> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..forward();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: AnimatedBuilder(animation: _c, builder: (_, _) => CustomPaint(painter: _SparkPainter(_c.value))),
  );
}

class _SparkPainter extends CustomPainter {
  _SparkPainter(this.t);
  final double t;
  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0 || t >= 1) return;
    final c = Offset(size.width * 0.82, size.height * 0.45);
    final e = Curves.easeOutCubic.transform(t);
    for (var i = 0; i < 14; i++) {
      final a = i / 14 * 2 * math.pi + (i.isEven ? 0.2 : 0);
      final dist = (28 + (i % 3) * 14) * e;
      final p = c + Offset(math.cos(a), math.sin(a)) * dist;
      final paint = Paint()..color = (i % 3 == 0 ? CN.primary : CN.accent).withValues(alpha: (1 - t) * 0.9);
      canvas.drawCircle(p, (i % 3 == 0 ? 2.6 : 2.0) * (1 - t * 0.5), paint);
    }
  }

  @override
  bool shouldRepaint(_SparkPainter old) => old.t != t;
}
