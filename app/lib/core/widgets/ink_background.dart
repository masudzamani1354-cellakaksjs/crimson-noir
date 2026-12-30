import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/theme.dart';

/// Slow drifting crimson ink clouds + rising gold motes + faint floating kana.
/// Purely decorative; respects [enabled] (battery saver setting).
class InkBackground extends StatefulWidget {
  const InkBackground({super.key, this.enabled = true, this.child});
  final bool enabled;
  final Widget? child;

  /// How long the drift keeps moving after Home appears or after a touch; then it rests on its last frame, so a
  /// Home left alone draws no frames at all (perf 2026-12-31: idle screens must not keep the GPU busy).
  static const activeFor = Duration(seconds: 12);
  @override
  State<InkBackground> createState() => _InkBackgroundState();
}

class _InkBackgroundState extends State<InkBackground> {
  // The drift is slow (one cycle = 28 s), so it is drawn at ~30 frames a second from a timer instead of on every
  // vsync: on a 90/120 Hz phone that is a third to a quarter of the GPU work for the same look, and no frame is
  // scheduled in between. Paused while the page is covered (TickerMode off), under reduced motion and with
  // «حرکت‌های تزئینی» off.
  static const _cycleMs = 28000;
  static const _frame = Duration(milliseconds: 33);
  final ValueNotifier<double> _t = ValueNotifier(0);
  final Stopwatch _clock = Stopwatch();
  Timer? _timer;
  late final List<_Mote> _motes;

  @override
  void initState() {
    super.initState();
    final r = math.Random(7);
    _motes = List.generate(
      26,
      (i) => _Mote(r.nextDouble(), r.nextDouble(), 0.6 + r.nextDouble() * 1.8, 0.3 + r.nextDouble() * 0.7, r.nextDouble()),
    );
  }

  Timer? _rest;
  bool _resting = false;

  bool get _run => widget.enabled && !_resting && !CN.reduceMotion(context) && TickerMode.valuesOf(context).enabled;

  /// Wakes the drift up again (a touch on Home, Home shown again) for another [activeFor].
  void _wake() {
    _rest?.cancel();
    _resting = false;
    _rest = Timer(InkBackground.activeFor, () {
      _resting = true;
      if (mounted) _sync();
    });
    if (mounted) _sync();
  }

  void _sync() {
    if (_run && _timer == null) {
      _clock.start();
      _timer = Timer.periodic(_frame, (_) => _t.value = (_clock.elapsedMilliseconds % _cycleMs) / _cycleMs);
    } else if (!_run && _timer != null) {
      _timer!.cancel();
      _timer = null;
      _clock.stop();
    }
  }

  bool _wasShown = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final shown = TickerMode.valuesOf(context).enabled;
    if (shown && !_wasShown) {
      _wasShown = true;
      _wake();
      return;
    }
    if (!shown) _wasShown = false;
    _sync();
  }

  @override
  void didUpdateWidget(covariant InkBackground old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _rest?.cancel();
    _timer?.cancel();
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: ValueListenableBuilder<double>(
            valueListenable: _t,
            builder: (_, t, _) => CustomPaint(painter: _InkPainter(t, _motes)),
          ),
        ),
        if (widget.child != null)
          Listener(behavior: HitTestBehavior.translucent, onPointerDown: (_) => _wake(), child: widget.child!),
      ],
    );
  }
}

class _Mote {
  _Mote(this.x, this.y, this.r, this.speed, this.phase);
  final double x, y, r, speed, phase;
}

class _InkPainter extends CustomPainter {
  _InkPainter(this.t, this.motes);
  final double t;
  final List<_Mote> motes;

  static const _kana = ['あ', 'カ', '夜', '紅', 'の', '書', 'ン', '道'];
  static Color? _glyphColor;
  static final Map<int, TextPainter> _glyphCache = {};
  static const _steps = 12;

  static TextPainter _glyph(int i, double opacity, Color c) {
    if (_glyphColor != c) {
      _glyphCache.clear();
      _glyphColor = c;
    }
    final step = (opacity / 0.07 * _steps).round().clamp(0, _steps);
    return _glyphCache.putIfAbsent(i * 100 + step, () => TextPainter(
          text: TextSpan(text: _kana[i], style: TextStyle(fontFamily: CN.jaFont, fontSize: 34 + (i % 3) * 14.0, color: c.withValues(alpha: step / _steps * 0.07))),
          textDirection: TextDirection.ltr,
        )..layout());
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = CN.bg);
    final a = t * 2 * math.pi;

    void blob(double cx, double cy, double rad, double alpha) {
      final center = Offset(cx * size.width, cy * size.height);
      final r = rad * size.shortestSide;
      final p = Paint()
        ..shader = RadialGradient(
          colors: [
            CN.primary.withValues(alpha: alpha),
            CN.primary.withValues(alpha: alpha * 0.35),
            CN.primary.withValues(alpha: 0),
          ],
          stops: const [0, 0.45, 1],
        ).createShader(Rect.fromCircle(center: center, radius: r));
      canvas.drawCircle(center, r, p);
    }

    blob(0.85 + 0.08 * math.sin(a), 0.12 + 0.05 * math.cos(a * 1.3), 0.75, 0.16);
    blob(0.1 + 0.07 * math.cos(a * 0.8), 0.55 + 0.08 * math.sin(a), 0.6, 0.10);
    blob(0.6 + 0.1 * math.sin(a * 0.6 + 1), 0.95 + 0.04 * math.cos(a * 1.1), 0.7, 0.12);

    // gold motes rising (plain circles: a blur mask per mote cost more than the whole rest of the frame)
    final mote = Paint();
    for (final m in motes) {
      final y = (m.y - t * m.speed) % 1.0;
      final x = m.x + 0.015 * math.sin(a * 2 + m.phase * 6);
      final twinkle = 0.25 + 0.75 * ((math.sin(a * 3 + m.phase * 10) + 1) / 2);
      mote.color = CN.accent.withValues(alpha: 0.30 * twinkle);
      canvas.drawCircle(Offset(x * size.width, y * size.height), m.r, mote);
    }

    // faint floating glyphs: laid out once per colour and fade step (not 8 text layouts every frame, no layers)
    for (var i = 0; i < _kana.length; i++) {
      final ph = i / _kana.length;
      final y = (1.1 - ((t * 0.5 + ph) % 1.0) * 1.2);
      final x = 0.08 + (i * 0.37 % 0.84);
      final opacity = (0.035 + 0.03 * math.sin(a + i)).clamp(0.0, 1.0);
      canvas.save();
      canvas.translate(x * size.width, y * size.height);
      canvas.rotate(0.15 * math.sin(a + i));
      _glyph(i, opacity, CN.text).paint(canvas, Offset.zero);
      canvas.restore();
    }

    // vignette
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = RadialGradient(
          radius: 1.1,
          colors: [CN.bg.withValues(alpha: 0), CN.bg.withValues(alpha: 0.75)],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(covariant _InkPainter old) => old.t != t;
}
