import 'dart:async';
// Opening animation (≈2.8 s, 60 fps, CustomPainter only — no shaders). Storyboard:
//  1) black + faint film grain / scanline flicker
//  2) burgundy speed streaks rush in from the left (race car passing) with a light screen shake
//  3) C and N slam in (italic, motion-blur ghosts, overshoot); a white neon outline traces itself around them
//  4) the swoosh slashes under the letters like a katana cut: white blade flash, spark burst, crimson embers
//  5) a crimson glow pulse + shockwave ring
//  6) title glitch-decodes 紅黒 → «Crimson Noir» (Pearl) with the gold tagline «ژاپنی ⇄ فارسی» fading in RTL
//  7) push-in, then the last frame cross-fades into Home (ThemeSwapFade snapshot, 650 ms).
// Progress is frame-driven (≤ 50 ms per frame), so a busy start-up slows the intro instead of skipping scenes;
// start-up work (SplashGate.startup) runs in parallel and the splash leaves only when BOTH are done.
// No tap-to-skip: it advances to Home only when the animation completes (and start-up is done). Settings → «انیمیشن شروع»: کامل / کوتاه / خاموش, and an optional whoosh sound (off by default).
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../core/mode/app_side.dart';
import '../features/tour/first_run_tour.dart';

import '../audio/voice_service.dart';
import '../core/services.dart';
import '../features/update/app_update.dart' show AppUpdateGate;
import 'app.dart';
import 'theme.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, this.onDone, this.ready});

  /// Test hook; defaults to cross-fading into Home.
  final VoidCallback? onDone;

  /// Start-up work to wait for (defaults to [SplashGate.startup]).
  final Future<void>? ready;
  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

/// Logo geometry (assets/brand/logo_parts.json, normalised 0..1 from the chosen CN1 logo).
class LogoParts {
  LogoParts(this.c, this.n, this.swoosh);
  final Path c, n, swoosh;

  static Future<LogoParts?> load() async {
    try {
      final j = jsonDecode(await rootBundle.loadString('assets/brand/logo_parts.json')) as Map<String, dynamic>;
      Path p(String k) {
        final path = Path()..fillType = PathFillType.evenOdd;
        for (final ring in j[k] as List) {
          final pts = [for (final q in ring as List) Offset(((q as List)[0] as num).toDouble(), (q[1] as num).toDouble())];
          if (pts.length < 3) continue;
          path.addPolygon(pts, true);
        }
        return path;
      }

      return LogoParts(p('C'), p('N'), p('swoosh'));
    } catch (_) {
      return null;
    }
  }
}

/// Logo fill from the active theme: the mark colour, or the full spectrum (Rainbow).
ui.Shader cnLogoShader(Offset a, Offset b, Color mark, Color deep) {
  final sp = CN.spectrum;
  if (sp == null) return ui.Gradient.linear(a, b, [mark, deep]);
  return ui.Gradient.linear(Offset(0, a.dy), Offset(1, b.dy), sp, [for (var i = 0; i < sp.length; i++) i / (sp.length - 1)]);
}

/// The CN1 logo (final frame of the intro), recoloured from the active theme.
class CNLogo extends StatelessWidget {
  const CNLogo({super.key, this.size = 72});
  final double size;
  static Future<LogoParts?>? _parts;
  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: FutureBuilder<LogoParts?>(
      future: _parts ??= LogoParts.load(),
      builder: (context, snap) => snap.data == null
          ? const SizedBox.shrink()
          : RepaintBoundary(child: CustomPaint(painter: _LogoPainter(snap.data!, CN.logoMark, CN.logoOutline, CN.bg))),
    ),
  );
}

class _LogoPainter extends CustomPainter {
  _LogoPainter(this.p, this.mark, this.outline, this.bg);
  final LogoParts p;
  final Color mark, outline, bg;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width, size.height);
    final fill = Paint()..shader = cnLogoShader(const Offset(0, 0.32), const Offset(0, 0.68), mark, Color.lerp(mark, bg, 0.18)!);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.013
      ..strokeJoin = StrokeJoin.miter
      ..color = outline;
    for (final path in [p.c, p.n]) {
      canvas.drawPath(path, fill);
      canvas.drawPath(path, line);
    }
    canvas.drawPath(p.swoosh, fill);
    canvas.drawPath(p.swoosh, line..strokeWidth = 0.009);
  }

  @override
  bool shouldRepaint(_LogoPainter o) => o.mark != mark || o.outline != outline || o.bg != bg || o.p != p;
}

/// Start-up work that runs WHILE the intro plays (services, database, voices). The splash leaves only when both
/// the animation has played to its last frame and this future has completed, so slow start-up never cuts the
/// animation and a fast one never shortens it. main() sets it; tests can pass their own to [SplashScreen].
class SplashGate {
  static Future<void>? startup;

  /// Completes when the intro has handed over to Home / the first screen (a tapped notification's page opens
  /// after it, never under the intro).
  static Completer<void> handedOver = Completer<void>();

  /// The logo geometry, loading since main() started (before the first frame), so the intro's ticker starts on
  /// its first frame instead of waiting for an asset read queued behind start-up work.
  static Future<LogoParts?>? logoParts;

  /// Intro mode read straight from preferences in main() (AppServices may still be starting).
  static String? introMode;
  static bool? introSound;

  /// Longest step the animation takes in one frame. A janky start-up frame (the phone busy loading) slows the
  /// intro down instead of skipping whole scenes, so every scene is seen and the ending is never cut.
  static const maxFrameStep = Duration(milliseconds: 50);

  /// Cross-fade from the intro's last frame into the app.
  static const crossFade = Duration(milliseconds: 650);
}

class _SplashScreenState extends State<SplashScreen> with TickerProviderStateMixin {
  late final AnimationController _c;
  Ticker? _ticker;
  Duration _lastTick = Duration.zero;
  LogoParts? _parts;
  bool _animDone = false;
  bool _ready = false;
  bool _done = false;
  AudioPlayer? _sfx;

  String get _mode => SplashGate.introMode ?? (AppServices.isReady ? AppServices.I.settings.introMode : 'full');

  @override
  void initState() {
    super.initState();
    final ms = _mode == 'short' ? 1500 : 2800;
    _c = AnimationController(vsync: this, duration: Duration(milliseconds: ms));
    // in-app updater: asks the server while the intro plays (≤ 6 s; offline → null, the app opens normally)
    final upd = widget.ready != null
        ? Future<void>.value()
        : (SplashGate.startup ?? Future<void>.value()).catchError((Object _) {}).then((_) => AppUpdateGate.check(AppServices.isReady ? AppServices.I.settings.baseUrl : null)).then((_) {}, onError: (Object _) {});
    Future.wait([(widget.ready ?? SplashGate.startup ?? Future<void>.value()).catchError((Object _) {}), upd]).whenComplete(() {
      _ready = true;
      _maybeFinish();
    });
    if (_mode == 'off') {
      _animDone = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeFinish());
      return;
    }
    (SplashGate.logoParts ?? LogoParts.load()).then((p) {
      if (!mounted) return;
      setState(() => _parts = p);
      _start();
      _haptics();
      _sound();
    });
  }

  /// Frame-driven progress: each frame advances by its real duration, capped at [SplashGate.maxFrameStep].
  void _start() {
    final total = _c.duration!.inMicroseconds;
    _ticker = createTicker((elapsed) {
      var dt = elapsed - _lastTick;
      _lastTick = elapsed;
      if (dt > SplashGate.maxFrameStep) dt = SplashGate.maxFrameStep;
      var v = (_c.value + dt.inMicroseconds / total).clamp(0.0, 1.0);
      // a machine that draws only a few frames a second (software rendering, no GPU) must not drag the intro on:
      // after three times its length in real time it ends
      if (elapsed.inMicroseconds >= total * 3) v = 1.0;
      _c.value = v;
      if (v >= 1.0) {
        _ticker?.stop();
        _animDone = true;
        _maybeFinish();
      }
    })..start();
  }

  void _haptics() {
    final total = _c.duration!.inMilliseconds;
    Future<void>.delayed(Duration(milliseconds: (total * 0.24).round()), Haptics.light);
    Future<void>.delayed(Duration(milliseconds: (total * 0.6).round()), Haptics.medium);
  }

  void _sound() {
    final on = SplashGate.introSound ?? (AppServices.isReady && AppServices.I.settings.introSound);
    if (!on) return;
    try {
      final sfx = _sfx = AudioPlayer();
      VoiceService.clipSource('brand/intro_whoosh.ogg').then((src) => sfx.play(src, volume: 0.8)).catchError((Object _) {});
    } catch (_) {}
  }

  void _maybeFinish() {
    if (_done || !mounted || !_animDone || !_ready) return;
    _done = true;
    if (!SplashGate.handedOver.isCompleted) SplashGate.handedOver.complete();
    if (widget.onDone != null) {
      widget.onDone!();
    } else {
      // the last intro frame dissolves over Home (snapshot cross-fade in the app shell)
      ThemeSwapFade.crossFadeHook?.call(SplashGate.crossFade, zoom: 0.12);
      context.go(AppUpdateGate.locked ? '/update' : firstRunLocation());
    }
  }

  /// For tests: animation progress 0..1 and whether the splash is waiting for start-up.
  @visibleForTesting
  double get progress => _c.value;
  @visibleForTesting
  bool get waitingForStartup => _animDone && !_ready;

  @override
  void dispose() {
    _ticker?.dispose();
    _c.dispose();
    _sfx?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: CN.bg,
      body: AnimatedBuilder(
          animation: _c,
          builder: (context, _) {
            final t = _c.value;
            // last scene: a gentle push-in; the cross-fade into Home finishes the zoom-through
            final zoom = Curves.easeInCubic.transform(_seg(t, 0.9, 1.0));
            return Opacity(
              opacity: 1 - zoom * 0.15,
              child: Transform.scale(
                scale: 1 + zoom * 0.35,
                child: Stack(fit: StackFit.expand, children: [
                  RepaintBoundary(child: CustomPaint(painter: _IntroPainter(t, _parts))),
                  _Title(t: t),
                ]),
              ),
            );
          },
      ),
    );
  }
}

double _seg(double t, double a, double b) => ((t - a) / (b - a)).clamp(0.0, 1.0);

class _IntroPainter extends CustomPainter {
  _IntroPainter(this.t, this.parts);
  final double t;
  final LogoParts? parts;

  // The CN1 logo recoloured from the active theme: mark = logoMark (Crimson Noir: burgundy),
  // outline / sparks = logoOutline, embers = primary, motes = accent.
  final Color burgundy = CN.logoMark;
  final Color burgundyDeep = Color.lerp(CN.logoMark, CN.bg, 0.18)!;
  final Color white = CN.logoOutline;

  @override
  void paint(Canvas canvas, Size size) {
    final rnd = math.Random((t * 60).floor()); // per-frame noise, deterministic
    // 1) grain + scanlines: a handful of draw calls per frame (points batched by brightness, the scanlines one
    // cached path) instead of ~500 separate circles and rects, which software rasterisers (no GPU) choked on
    final gAlpha = 0.05 + 0.05 * rnd.nextDouble();
    const buckets = 4;
    final pts = List.generate(buckets, (_) => Float32List(2 * 65));
    final fill = List.filled(buckets, 0);
    for (var i = 0; i < 260; i++) {
      final x = rnd.nextDouble() * size.width, y = rnd.nextDouble() * size.height;
      final b = (rnd.nextDouble() * buckets).floor().clamp(0, buckets - 1);
      if (fill[b] >= 65) continue;
      pts[b][2 * fill[b]] = x;
      pts[b][2 * fill[b] + 1] = y;
      fill[b]++;
    }
    final grain = Paint()
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    for (var b = 0; b < buckets; b++) {
      if (fill[b] == 0) continue;
      grain.color = white.withValues(alpha: gAlpha * (b + 0.5) / buckets);
      canvas.drawRawPoints(ui.PointMode.points, Float32List.sublistView(pts[b], 0, 2 * fill[b]), grain);
    }
    final scan = Paint()..color = white.withValues(alpha: 0.025 + (rnd.nextDouble() < 0.12 ? 0.04 : 0));
    canvas.drawPath(_scanlines(size), scan);

    final logoSize = math.min(size.width, size.height) * 1.08;
    final origin = Offset((size.width - logoSize) / 2, size.height * 0.40 - logoSize / 2);
    // 2) shake
    final shakeK = _seg(t, 0.10, 0.34);
    final shake = shakeK > 0 && shakeK < 1 ? Offset(math.sin(t * 190) * 6 * (1 - shakeK), math.cos(t * 160) * 3 * (1 - shakeK)) : Offset.zero;
    canvas.save();
    canvas.translate(shake.dx, shake.dy);

    // 2) speed streaks
    final st = _seg(t, 0.05, 0.34);
    if (st > 0 && st < 1) {
      final r = math.Random(42);
      for (var i = 0; i < 26; i++) {
        final y = size.height * (0.22 + 0.4 * r.nextDouble());
        final speed = 1.3 + r.nextDouble();
        final delay = r.nextDouble() * 0.45;
        final p = ((st - delay) * speed).clamp(0.0, 1.6);
        if (p <= 0) continue;
        final head = -size.width * 0.3 + p * size.width * 1.5;
        final len = size.width * (0.25 + 0.5 * r.nextDouble());
        final th = 1.5 + 5 * r.nextDouble();
        final paint = Paint()
          ..shader = ui.Gradient.linear(Offset(head - len, y), Offset(head, y), [burgundy.withValues(alpha: 0), (i % 5 == 0 ? CN.primary : burgundy).withValues(alpha: 0.9)])
          ..strokeWidth = th
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(Offset(head - len, y), Offset(head, y), paint);
      }
    }

    final lp = parts;
    if (lp != null) {
      canvas.save();
      canvas.translate(origin.dx, origin.dy);
      canvas.scale(logoSize);
      final center = const Offset(0.5, 0.48);
      final fill = Paint()
        ..shader = cnLogoShader(const Offset(0, 0.32), const Offset(0, 0.68), burgundy, burgundyDeep);

      // 3) C and N slam in with ghosts and overshoot
      void slam(Path path, double a, double b, Offset from) {
        final k = _seg(t, a, b);
        if (k <= 0) return;
        final e = Curves.easeOutBack.transform(k);
        final off = Offset.lerp(from, Offset.zero, e)!;
        if (k < 1) {
          for (var g = 3; g >= 1; g--) {
            final ge = Curves.easeOutBack.transform((k - g * 0.07).clamp(0.0, 1.0));
            final goff = Offset.lerp(from, Offset.zero, ge)!;
            canvas.drawPath(path.shift(goff), Paint()..color = burgundy.withValues(alpha: 0.18 * (4 - g) / 3));
          }
        }
        canvas.drawPath(path.shift(off), fill);
      }

      slam(lp.c, 0.22, 0.40, const Offset(-0.9, 0));
      slam(lp.n, 0.28, 0.46, const Offset(0.9, -0.05));

      // neon outline tracing
      final trace = _seg(t, 0.40, 0.62);
      if (trace > 0) {
        for (final (path, w) in [(lp.c, 0.013), (lp.n, 0.013)]) {
          final glow = Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = w * 2.4
            ..color = white.withValues(alpha: 0.35 * (1 - _seg(t, 0.62, 0.8) * 0.6))
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.008);
          final line = Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = w
            ..strokeJoin = StrokeJoin.miter
            ..color = white;
          final part = _partial(path, trace);
          canvas.drawPath(part, glow);
          canvas.drawPath(part, line);
        }
      }

      // 4) katana swoosh
      final cut = _seg(t, 0.58, 0.68);
      if (cut > 0) {
        final b = lp.swoosh.getBounds();
        final x = b.left + b.width * Curves.easeOutExpo.transform(cut);
        canvas.save();
        canvas.clipRect(Rect.fromLTRB(b.left - 0.01, b.top - 0.02, x, b.bottom + 0.02));
        canvas.drawPath(lp.swoosh, fill);
        canvas.drawPath(lp.swoosh, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.009
          ..color = white);
        canvas.restore();
        // blade flash
        final flash = 1 - _seg(t, 0.62, 0.72);
        if (flash > 0) {
          final blade = Paint()
            ..shader = ui.Gradient.linear(Offset(b.left, b.bottom), Offset(x, b.top), [white.withValues(alpha: 0), white.withValues(alpha: flash)])
            ..strokeWidth = 0.006 + 0.01 * flash
            ..strokeCap = StrokeCap.round;
          canvas.drawLine(Offset(b.left - 0.05, b.bottom + 0.01), Offset(x + 0.03, b.top - 0.005), blade);
        }
        // sparks + embers from the blade tip
        final burst = _seg(t, 0.64, 0.86);
        if (burst > 0 && burst < 1) {
          final tip = Offset(b.right, b.top);
          final r = math.Random(7);
          for (var i = 0; i < 34; i++) {
            final ang = -math.pi * 0.95 + r.nextDouble() * math.pi * 1.2;
            final sp = 0.12 + r.nextDouble() * 0.35;
            final ember = i % 3 == 0;
            final pos = tip + Offset(math.cos(ang), math.sin(ang)) * sp * burst + Offset(0, ember ? 0.25 * burst * burst : 0);
            final alpha = (1 - burst) * (ember ? 0.95 : 0.85);
            canvas.drawCircle(pos, ember ? 0.006 + 0.004 * r.nextDouble() : 0.003, Paint()..color = (ember ? CN.primary : (i.isEven ? white : CN.accent)).withValues(alpha: alpha));
          }
        }
      }

      // 5) shockwave ring + glow pulse
      final wave = _seg(t, 0.66, 0.9);
      if (wave > 0 && wave < 1) {
        final e = Curves.easeOutCubic.transform(wave);
        canvas.drawCircle(center, 0.08 + 0.6 * e, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.02 * (1 - e) + 0.002
          ..color = CN.primary.withValues(alpha: 0.75 * (1 - e)));
        canvas.drawCircle(center, 0.3 + 0.1 * e, Paint()
          ..color = CN.primary.withValues(alpha: 0.10 * (1 - e))
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.06));
      }
      canvas.restore();
    }
    canvas.restore();
  }

  static Path? _scanPath;
  static Size? _scanSize;

  /// One path holding every scanline (1 px every 4 px) for [size], kept until the size changes.
  static Path _scanlines(Size size) {
    if (_scanPath != null && _scanSize == size) return _scanPath!;
    final p = Path();
    for (var y = 0.0; y < size.height; y += 4) {
      p.addRect(Rect.fromLTWH(0, y, size.width, 1));
    }
    _scanSize = size;
    return _scanPath = p;
  }

  /// The first [k] (0..1) of every contour's length.
  static Path _partial(Path p, double k) {
    final out = Path();
    for (final m in p.computeMetrics()) {
      out.addPath(m.extractPath(0, m.length * k), Offset.zero);
    }
    return out;
  }

  @override
  bool shouldRepaint(_IntroPainter old) => old.t != t || old.parts != parts;
}

/// 6) glitch decode 紅黒 → Crimson Noir, then the gold tagline sliding in from the right (RTL).
class _Title extends StatelessWidget {
  const _Title({required this.t});
  final double t;
  static const _target = 'Crimson Noir';
  static const _glyphs = '紅黒夜刃#%&@\$*01ア漢ノワール';

  @override
  Widget build(BuildContext context) {
    final k = _seg(t, 0.70, 0.88);
    if (k <= 0) return const SizedBox.shrink();
    final rnd = math.Random((t * 40).floor());
    String text;
    if (k < 0.18) {
      text = '紅黒';
    } else {
      final revealed = (((k - 0.18) / 0.82) * _target.length).floor();
      text = String.fromCharCodes([
        for (var i = 0; i < _target.length; i++)
          i < revealed || _target[i] == ' ' ? _target.codeUnitAt(i) : _glyphs.codeUnitAt(rnd.nextInt(_glyphs.length)),
      ]);
    }
    final glitch = k < 0.9 ? (rnd.nextDouble() - 0.5) * 6 : 0.0;
    final tag = _seg(t, 0.80, 0.94);
    return Align(
      alignment: const Alignment(0, 0.42),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Stack(children: [
          if (glitch != 0)
            Transform.translate(
              offset: Offset(glitch, 0),
              child: Text(text, textDirection: TextDirection.ltr, style: _style.copyWith(color: CN.primary.withValues(alpha: 0.6))),
            ),
          Text(text, textDirection: TextDirection.ltr, style: _style.copyWith(color: CN.text.withValues(alpha: (k * 3).clamp(0.0, 1.0)))),
        ]),
        const SizedBox(height: 8),
        Opacity(
          opacity: tag,
          child: Transform.translate(
            offset: Offset(40 * (1 - Curves.easeOutCubic.transform(tag)), 0),
            child: Text(tr('ژاپنی ⇄ فارسی', '日本語 ⇄ ペルシア語'), textDirection: AppSideController.I.value.textDirection, style: TextStyle(fontFamily: CN.faFont, fontFamilyFallback: const [CN.jaFont], fontSize: 18, color: CN.accent, fontWeight: FontWeight.w700, letterSpacing: 1)),
          ),
        ),
      ]),
    );
  }

  static const _style = TextStyle(fontFamily: CN.faFont, fontFamilyFallback: [CN.jaFont], fontSize: 38, fontWeight: FontWeight.w800, letterSpacing: 1.5);
}

/// Where the app goes after the intro: the side picker on first run, then the theme picker, then Home.
String firstRunLocation() => !AppSideController.I.chosen
    ? '/side-setup'
    : ThemeController.I.hasSelectedTheme
        ? FirstRunTour.home()
        : '/theme-setup';
