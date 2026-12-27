import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';

import '../../app/theme.dart';
import '../../core/device_tier.dart';
import '../../core/widgets/cn_widgets.dart';
import '../dictionary/dict_db.dart';
import 'stroke_engine.dart';

/// Parsed strokes for a character (cached).
class StrokeTemplate {
  StrokeTemplate(this.set) : strokes = [for (final d in set.paths) ParsedStroke.parse(d)];
  final StrokeSet set;
  final List<ParsedStroke> strokes;
  List<List<Offset>> get polylines => [for (final s in strokes) s.points];

  /// Parsed outlines kept, least recently used first (audit 2026-12-27: unbounded, 3000 kanji opened in a long
  /// session added ~55 MB; capped at 160, halved on low-RAM phones, dropped under memory pressure).
  static final Map<String, StrokeTemplate?> _cache = {};
  static int maxCached = DeviceTier.I.scaled(160, min: 40);

  static StrokeTemplate? of(String ch) {
    if (_cache.containsKey(ch)) {
      final hit = _cache.remove(ch);
      return _cache[ch] = hit; // most recently used last
    }
    final s = DictDb.instance.strokes(ch);
    while (_cache.length >= maxCached) {
      _cache.remove(_cache.keys.first);
    }
    return _cache[ch] = s == null ? null : StrokeTemplate(s);
  }

  static int get cachedCount => _cache.length;
  static void clearCache() => _cache.clear();
}

/// Square writing-paper background: border, dashed centre cross.
void paintGuide(Canvas canvas, Size size, {double opacity = 1}) {
  final r = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(22));
  canvas.drawRRect(r, Paint()..color = CN.surface.withValues(alpha: opacity));
  canvas.drawRRect(
    r,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = CN.text.withValues(alpha: 0.08 * opacity),
  );
  final dash = Paint()
    ..color = CN.text.withValues(alpha: 0.09 * opacity)
    ..strokeWidth = 1;
  const seg = 7.0, gap = 6.0;
  for (var x = 0.0; x < size.width; x += seg + gap) {
    canvas.drawLine(Offset(x, size.height / 2), Offset(math.min(x + seg, size.width), size.height / 2), dash);
  }
  for (var y = 0.0; y < size.height; y += seg + gap) {
    canvas.drawLine(Offset(size.width / 2, y), Offset(size.width / 2, math.min(y + seg, size.height)), dash);
  }
}

void _arrowHead(Canvas canvas, Offset tip, double angle, double size, Paint p) {
  final path = Path()
    ..moveTo(tip.dx, tip.dy)
    ..lineTo(tip.dx - size * math.cos(angle - 0.45), tip.dy - size * math.sin(angle - 0.45))
    ..lineTo(tip.dx - size * math.cos(angle + 0.45), tip.dy - size * math.sin(angle + 0.45))
    ..close();
  canvas.drawPath(path, p);
}

/// Draws an arrow along [metric] from [from]..[to] (fractions of its length), offset to the side.
void paintDirectionArrow(Canvas canvas, ui.PathMetric metric, Paint paint, {double from = 0.25, double to = 0.65, double side = 6}) {
  final a = metric.getTangentForOffset(metric.length * from);
  final b = metric.getTangentForOffset(metric.length * to);
  if (a == null || b == null || metric.length < 8) return;
  Offset off(ui.Tangent t) => t.position + Offset(-t.vector.dy, t.vector.dx) * side;
  final path = Path()..moveTo(off(a).dx, off(a).dy);
  for (var k = 1; k <= 10; k++) {
    final t = metric.getTangentForOffset(metric.length * (from + (to - from) * k / 10));
    if (t != null) path.lineTo(off(t).dx, off(t).dy);
  }
  canvas.drawPath(path, paint..style = PaintingStyle.stroke);
  _arrowHead(canvas, off(b), math.atan2(b.vector.dy, b.vector.dx), 3.2, Paint()..color = paint.color);
}

/// Animated stroke-order playback: numbered strokes, start dots, direction arrows, step by step.
class StrokeOrderPlayer extends StatefulWidget {
  const StrokeOrderPlayer({super.key, required this.template, this.size = 260, this.autoPlay = true, this.showControls = true});
  final StrokeTemplate template;
  final double size;
  final bool autoPlay;
  final bool showControls;

  @override
  State<StrokeOrderPlayer> createState() => _StrokeOrderPlayerState();
}

class _StrokeOrderPlayerState extends State<StrokeOrderPlayer> with SingleTickerProviderStateMixin {
  late AnimationController _c;
  late List<ui.PathMetric> _metrics;
  late List<double> _starts; // cumulative fractions (with a pause between strokes)
  double _speed = 1;

  static const _pause = 0.35; // pause between strokes, in "stroke-length units" relative to avg

  @override
  void initState() {
    super.initState();
    _prepare();
    _c = AnimationController(vsync: this, duration: _duration)..addListener(() => setState(() {}));
    if (widget.autoPlay) {
      Future.delayed(const Duration(milliseconds: 350), () {
        if (mounted) _c.forward(from: 0);
      });
    }
  }

  void _prepare() {
    _metrics = [for (final s in widget.template.strokes) s.path.computeMetrics().first];
    final lens = [for (final m in _metrics) m.length + 18];
    final avg = lens.isEmpty ? 1 : lens.reduce((a, b) => a + b) / lens.length;
    final total = lens.fold<double>(0, (a, b) => a + b) + avg * _pause * lens.length;
    _starts = [];
    var acc = 0.0;
    for (final l in lens) {
      _starts.add(acc / total);
      acc += l + avg * _pause;
    }
    _starts.add(1);
    _ends = [for (var i = 0; i < lens.length; i++) _starts[i] + lens[i] / total];
  }

  late List<double> _ends;

  Duration get _duration => Duration(milliseconds: ((600 + 700 * widget.template.strokes.length) / _speed).round());

  @override
  void didUpdateWidget(covariant StrokeOrderPlayer old) {
    super.didUpdateWidget(old);
    if (old.template != widget.template) {
      _prepare();
      _c.duration = _duration;
      _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  /// Per-stroke progress 0..1 for the current controller value.
  List<double> get _progress => [
    for (var i = 0; i < _metrics.length; i++) ((_c.value - _starts[i]) / (_ends[i] - _starts[i])).clamp(0.0, 1.0),
  ];

  int get _current {
    final p = _progress;
    for (var i = 0; i < p.length; i++) {
      if (p[i] < 1) return i;
    }
    return p.length - 1;
  }

  void _step(int delta) {
    _c.stop();
    final cur = _current;
    final curDone = _progress[cur] >= 1;
    double target;
    if (delta > 0) {
      final i = curDone ? math.min(cur + 1, _metrics.length - 1) : cur;
      target = _ends[i];
    } else {
      final i = curDone ? cur - 1 : cur - 1;
      target = i < 0 ? 0 : _ends[i];
    }
    _c.animateTo(target, duration: const Duration(milliseconds: 650), curve: Curves.easeInOut).whenComplete(() {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final n = _metrics.length;
    final playing = _c.isAnimating;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox.square(
          dimension: widget.size,
          child: CustomPaint(painter: _PlayerPainter(widget.template, _metrics, _progress, widget.template.set.numberPositions)),
        ),
        if (widget.showControls) ...[
          const SizedBox(height: 10),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _CtlButton(icon: Icons.skip_previous_rounded, tooltip: 'خط قبلی', onTap: () => _step(-1)),
                const SizedBox(width: 8),
                _CtlButton(
                  icon: playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  tooltip: playing ? 'توقف' : 'پخش',
                  big: true,
                  onTap: () {
                    if (playing) {
                      _c.stop();
                    } else if (_c.value >= 1) {
                      _c.forward(from: 0);
                    } else {
                      _c.forward();
                    }
                    setState(() {});
                  },
                ),
                const SizedBox(width: 8),
                _CtlButton(icon: Icons.skip_next_rounded, tooltip: 'خط بعدی', onTap: () => _step(1)),
                const SizedBox(width: 8),
                _CtlButton(icon: Icons.replay_rounded, tooltip: 'از اول', onTap: () => _c.forward(from: 0)),
                const SizedBox(width: 8),
                _CtlButton(
                  label:
                      '${_speed == 1
                          ? '1'
                          : _speed == 0.5
                          ? '½'
                          : '2'}×',
                  tooltip: 'سرعت',
                  onTap: () {
                    setState(() => _speed = _speed == 1 ? 0.5 : (_speed == 0.5 ? 2 : 1));
                    final v = _c.value;
                    final was = _c.isAnimating;
                    _c.duration = _duration;
                    if (was) _c.forward(from: v);
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text('خط ${faDigits(math.min(_current + 1, n))} از ${faDigits(n)}', style: TextStyle(fontSize: 12, color: CN.textDim)),
        ],
      ],
    );
  }
}

class _CtlButton extends StatelessWidget {
  const _CtlButton({this.icon, this.label, required this.tooltip, required this.onTap, this.big = false});
  final IconData? icon;
  final String? label;
  final String tooltip;
  final VoidCallback onTap;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final s = big ? 52.0 : 48.0; // ≥ 48 dp tap targets
    return Tooltip(
      message: tooltip,
      child: Material(
        color: big ? CN.primary : CN.surfaceHigh,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox.square(
            dimension: s,
            child: Center(
              child: icon != null
                  ? Icon(icon, color: CN.text, size: big ? 30 : 22)
                  : Text(label!, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
            ),
          ),
        ),
      ),
    );
  }
}

class _PlayerPainter extends CustomPainter {
  _PlayerPainter(this.t, this.metrics, this.progress, this.numbers);
  final StrokeTemplate t;
  final List<ui.PathMetric> metrics;
  final List<double> progress;
  final List<(double, double)> numbers;

  @override
  void paint(Canvas canvas, Size size) {
    paintGuide(canvas, size);
    final k = size.width / kvgSize;
    canvas.save();
    canvas.scale(k);
    final ghost = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 5.2
      ..color = CN.text.withValues(alpha: 0.10);
    for (final s in t.strokes) {
      canvas.drawPath(s.path, ghost);
    }
    final ink = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 5.2;
    final current = progress.indexWhere((p) => p > 0 && p < 1);
    for (var i = 0; i < metrics.length; i++) {
      final p = progress[i];
      if (p <= 0) continue;
      final m = metrics[i];
      final part = m.extractPath(0, m.length * p);
      final active = i == current;
      ink.color = active ? CN.primary : CN.text;
      if (active) {
        canvas.drawPath(
          part,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 9
            ..color = CN.primary.withValues(alpha: 0.18)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
        );
      }
      canvas.drawPath(part, ink);
      // moving pen tip
      if (active) {
        final tan = m.getTangentForOffset(m.length * p);
        if (tan != null) {
          canvas.drawCircle(tan.position, 3.4, Paint()..color = CN.text);
          canvas.drawCircle(tan.position, 2.0, Paint()..color = CN.primary);
        }
      }
    }
    // start dots, arrows and numbers for strokes started so far + the next one
    final next = progress.indexWhere((p) => p < 1);
    for (var i = 0; i < metrics.length; i++) {
      final show = progress[i] > 0 || i == next;
      if (!show) continue;
      final m = metrics[i];
      final start = m.getTangentForOffset(0)?.position;
      if (start != null) {
        canvas.drawCircle(start, 2.6, Paint()..color = (i == next || i == current) ? CN.primary : CN.accent.withValues(alpha: 0.85));
      }
      if (i == current || (i == next && progress[i] == 0)) {
        paintDirectionArrow(
          canvas,
          m,
          Paint()
            ..strokeWidth = 1.1
            ..color = CN.accent.withValues(alpha: 0.95),
        );
      }
      if (i < numbers.length) {
        final (x, y) = numbers[i];
        final tp = TextPainter(
          text: TextSpan(
            text: '${i + 1}',
            style: TextStyle(fontSize: 7.2, fontWeight: FontWeight.w800, color: i == current ? CN.primary : CN.accent, fontFamily: CN.faFont),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x - 0.5, y - tp.height + 1.5));
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _PlayerPainter old) => true;
}

/// Finger practice canvas. Reports finished strokes through [onChanged].
/// Finger-drawing canvas. Every pointer-down starts a new stroke, so any number of strokes can be
/// drawn (one per stroke of the character) until [enabled] turns false (after "check").
///
/// Pointer events are read with a raw [Listener] (no pan slop: the ink starts under the finger and is
/// repainted on every move), and an eager recognizer claims the gesture arena so the surrounding
/// scroll view can never steal a vertical stroke.
class PracticeCanvas extends StatefulWidget {
  const PracticeCanvas({
    super.key,
    required this.template,
    required this.strokes,
    required this.onChanged,
    this.showGhost = true,
    this.report,
    this.enabled = true,
  });
  final StrokeTemplate template;
  final List<List<Offset>> strokes;
  final ValueChanged<List<List<Offset>>> onChanged;
  final bool showGhost;
  final StrokeReport? report;
  final bool enabled;

  @override
  State<PracticeCanvas> createState() => _PracticeCanvasState();
}

class _PracticeCanvasState extends State<PracticeCanvas> with SingleTickerProviderStateMixin {
  List<Offset>? _active;
  int? _pointer;

  /// Bumped on every pointer move: only the live-stroke layer listens, so drawing does not rebuild the widget or
  /// repaint the guide, the template and the finished strokes (their own layer) on every move.
  final ValueNotifier<int> _live = ValueNotifier(0);
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));

  @override
  void initState() {
    super.initState();
    _syncPulse();
  }

  @override
  void didUpdateWidget(covariant PracticeCanvas old) {
    super.didUpdateWidget(old);
    _syncPulse();
    if (!widget.enabled && _active != null) {
      _active = null;
      _pointer = null;
      _live.value++;
    }
  }

  void _syncPulse() {
    // the weak-stroke blink only runs while a report is shown
    if (widget.report != null) {
      if (!_pulse.isAnimating) _pulse.repeat();
    } else if (_pulse.isAnimating) {
      _pulse.stop();
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    _live.dispose();
    super.dispose();
  }

  void _down(PointerDownEvent e) {
    if (!widget.enabled || _pointer != null) return; // one finger draws; a second one is ignored
    // a mouse draws with the left button only: a right-click (context menu) or middle-click is not a stroke
    if (e.kind == PointerDeviceKind.mouse && (e.buttons & kPrimaryMouseButton) == 0) return;
    _pointer = e.pointer;
    _active = [e.localPosition];
    _live.value++;
  }

  void _move(PointerMoveEvent e) {
    final a = _active;
    if (e.pointer != _pointer || a == null) return;
    if ((e.localPosition - a.last).distance >= 1.0) {
      a.add(e.localPosition);
      _live.value++;
    }
  }

  void _up(PointerEvent e) {
    if (e.pointer != _pointer) return;
    final a = _active;
    _pointer = null;
    _active = null;
    _live.value++;
    if (a == null || !widget.enabled) {
      setState(() {});
      return;
    }
    final stroke = a.length > 1 && polylineLength(a) >= 2
        ? a
        // a tap: a dot stroke (e.g. dakuten) as a tiny segment
        : [a.first, a.first + const Offset(1.5, 1.5)];
    widget.onChanged([...widget.strokes, stroke]);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final side = math.min(c.maxWidth, c.maxHeight.isFinite ? c.maxHeight : c.maxWidth);
        return Center(
          child: SizedBox.square(
            dimension: side,
            child: RawGestureDetector(
              behavior: HitTestBehavior.opaque,
              gestures: {
                if (widget.enabled)
                  EagerGestureRecognizer: GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
                    () => EagerGestureRecognizer(),
                    (_) {},
                  ),
              },
              child: MouseRegion(
                // desktop: a precise cross-hair while the canvas takes strokes
                cursor: widget.enabled ? SystemMouseCursors.precise : MouseCursor.defer,
                child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: _down,
                onPointerMove: _move,
                onPointerUp: _up,
                onPointerCancel: _up,
                child: Stack(
                  children: [
                    // guide + template + finished strokes: repainted only when they change (or the weak-stroke blink runs)
                    RepaintBoundary(
                      child: CustomPaint(
                        size: Size.square(side),
                        painter: _PracticePainter(
                          template: widget.template,
                          strokes: widget.strokes,
                          ghost: widget.showGhost,
                          report: widget.report,
                          anim: _pulse,
                        ),
                      ),
                    ),
                    // the stroke being drawn: its own layer, repainted on every pointer move
                    RepaintBoundary(
                      child: CustomPaint(
                        key: const Key('practice-paint'),
                        size: Size.square(side),
                        painter: _LiveStrokePainter(this),
                      ),
                    ),
                  ],
                ),
              ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PracticePainter extends CustomPainter {
  _PracticePainter({required this.template, required this.strokes, this.active, required this.ghost, this.report, required this.anim})
    : super(repaint: anim);
  final StrokeTemplate template;
  final List<List<Offset>> strokes;
  final List<Offset>? active;
  final bool ghost;
  final StrokeReport? report;
  final Animation<double> anim;
  double get pulse => anim.value;

  @override
  void paint(Canvas canvas, Size size) {
    paintGuide(canvas, size);
    final k = size.width / kvgSize;
    final r = report;
    canvas.save();
    canvas.scale(k);
    if (ghost || r != null) {
      final weak = <int>{
        if (r != null)
          for (final f in r.weak)
            if (f.templateIndex >= 0) f.templateIndex,
      };
      for (var i = 0; i < template.strokes.length; i++) {
        final isWeak = weak.contains(i);
        final p = Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = r == null ? 6 : 6.5
          ..color = r == null
              ? CN.text.withValues(alpha: 0.09)
              : isWeak
              ? CN.primary.withValues(alpha: 0.28 + 0.22 * math.sin(pulse * math.pi * 2).abs())
              : CN.accent.withValues(alpha: 0.22);
        canvas.drawPath(template.strokes[i].path, p);
        if (r != null && isWeak) {
          final m = template.strokes[i].path.computeMetrics().first;
          final s = m.getTangentForOffset(0)?.position;
          if (s != null) canvas.drawCircle(s, 2.8, Paint()..color = CN.primary);
          paintDirectionArrow(
            canvas,
            m,
            Paint()
              ..strokeWidth = 1.2
              ..color = CN.primary,
          );
          if (i < template.set.numberPositions.length) {
            final (x, y) = template.set.numberPositions[i];
            final tp = TextPainter(
              text: TextSpan(
                text: '${i + 1}',
                style: TextStyle(fontSize: 8, fontWeight: FontWeight.w900, color: CN.primaryText),
              ),
              textDirection: TextDirection.ltr,
            )..layout();
            tp.paint(canvas, Offset(x - 0.5, y - tp.height + 1.5));
          }
        }
      }
    }
    canvas.restore();
    // user ink (canvas space)
    final ink = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = size.width * 0.045;
    Set<int> badUser = {};
    if (r != null) {
      badUser = {
        for (final f in r.weak)
          if (f.userIndex != null) f.userIndex!,
      };
    }
    void drawStroke(List<Offset> s, Color color) {
      if (s.length < 2) {
        canvas.drawCircle(s.first, ink.strokeWidth / 2, Paint()..color = color);
        return;
      }
      final path = Path()..moveTo(s.first.dx, s.first.dy);
      for (var i = 1; i < s.length - 1; i++) {
        final mid = Offset.lerp(s[i], s[i + 1], 0.5)!;
        path.quadraticBezierTo(s[i].dx, s[i].dy, mid.dx, mid.dy);
      }
      path.lineTo(s.last.dx, s.last.dy);
      canvas.drawPath(path, ink..color = color);
    }

    for (var i = 0; i < strokes.length; i++) {
      final color = r == null ? CN.text : (badUser.contains(i) ? CN.primary.withValues(alpha: 0.9) : CN.text.withValues(alpha: 0.92));
      drawStroke(strokes[i], color);
    }
    final a = active;
    if (a != null && a.isNotEmpty) paintLiveStroke(canvas, size, a);
  }

  @override
  bool shouldRepaint(covariant _PracticePainter old) => true;
}

/// The stroke under the finger: a soft crimson glow under bright ink.
void paintLiveStroke(Canvas canvas, Size size, List<Offset> a) {
  final w = size.width * 0.045;
  final glow = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..strokeWidth = w * 2.2
    ..color = CN.primary.withValues(alpha: 0.35)
    ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
  if (a.length > 1) {
    final gp = Path()..moveTo(a.first.dx, a.first.dy);
    for (final p in a.skip(1)) {
      gp.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(gp, glow);
  }
  final ink = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..strokeWidth = w
    ..color = CN.text;
  if (a.length < 2) {
    canvas.drawCircle(a.first, w / 2, Paint()..color = CN.text);
    return;
  }
  final path = Path()..moveTo(a.first.dx, a.first.dy);
  for (var i = 1; i < a.length - 1; i++) {
    final mid = Offset.lerp(a[i], a[i + 1], 0.5)!;
    path.quadraticBezierTo(a[i].dx, a[i].dy, mid.dx, mid.dy);
  }
  path.lineTo(a.last.dx, a.last.dy);
  canvas.drawPath(path, ink);
}

/// Paints only [_PracticeCanvasState._active], repainted by its [_PracticeCanvasState._live] ticks.
class _LiveStrokePainter extends CustomPainter {
  _LiveStrokePainter(this.state) : super(repaint: state._live);
  final _PracticeCanvasState state;

  /// The stroke being drawn right now (null between strokes); tests read it mid-stroke.
  List<Offset>? get active => state._active;

  @override
  void paint(Canvas canvas, Size size) {
    final a = state._active;
    if (a != null && a.isNotEmpty) paintLiveStroke(canvas, size, a);
  }

  @override
  bool shouldRepaint(covariant _LiveStrokePainter old) => old.state != state;
}

/// A static glyph rendering from stroke data (crisp at any size), optional stroke numbers.
class StrokeGlyph extends StatelessWidget {
  const StrokeGlyph({super.key, required this.template, this.size = 120, this.color, this.numbers = false, this.paper = false});
  final StrokeTemplate template;
  final double size;
  final Color? color;
  final bool numbers;
  final bool paper;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _GlyphPainter(template, color ?? CN.text, numbers, paper)),
  );
}

class _GlyphPainter extends CustomPainter {
  _GlyphPainter(this.t, this.color, this.numbers, this.paper);
  final StrokeTemplate t;
  final Color color;
  final bool numbers;
  final bool paper;

  @override
  void paint(Canvas canvas, Size size) {
    if (paper) paintGuide(canvas, size);
    canvas.save();
    canvas.scale(size.width / kvgSize);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 4.6
      ..color = color;
    for (final s in t.strokes) {
      canvas.drawPath(s.path, p);
    }
    if (numbers) {
      for (var i = 0; i < t.set.numberPositions.length; i++) {
        final (x, y) = t.set.numberPositions[i];
        final tp = TextPainter(
          text: TextSpan(
            text: '${i + 1}',
            style: TextStyle(fontSize: 7, fontWeight: FontWeight.w800, color: CN.accent),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x - 0.5, y - tp.height + 1.5));
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _GlyphPainter old) => old.t != t || old.color != color;
}
