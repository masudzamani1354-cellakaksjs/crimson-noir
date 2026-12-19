import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';

import '../core/services.dart';
import 'theme.dart';

/// Animated splash: a crimson ink brush stroke sweeps across and reveals the logo text.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});
  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));

  @override
  void initState() {
    super.initState();
    _c.forward();
    Future<void>.delayed(const Duration(milliseconds: 700), Haptics.light);
    _c.addStatusListener((s) {
      if (s == AnimationStatus.completed && mounted) {
        Future<void>.delayed(const Duration(milliseconds: 250), () {
          if (mounted) context.go('/');
        });
      }
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _skip() {
    if (mounted) context.go('/');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: CN.obsidian,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _skip,
        child: Center(
          child: AnimatedBuilder(
            animation: _c,
            builder: (context, _) {
              final t = _c.value;
              final brush = Curves.easeInOutCubic.transform((t / 0.55).clamp(0, 1));
              final reveal = Curves.easeOutCubic.transform(((t - 0.12) / 0.5).clamp(0, 1));
              final sub = ((t - 0.6) / 0.25).clamp(0.0, 1.0);
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 320,
                    height: 120,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Positioned.fill(child: CustomPaint(painter: _BrushPainter(brush, ((t - 0.45) / 0.3).clamp(0, 1)))),
                        Directionality(
                          textDirection: TextDirection.ltr,
                          child: ShaderMask(
                            blendMode: BlendMode.dstIn,
                            shaderCallback: (r) => LinearGradient(
                              colors: const [Colors.white, Colors.white, Colors.transparent],
                              stops: [0, reveal, (reveal + 0.12).clamp(0, 1)],
                            ).createShader(r),
                            child: const Text(
                              'Crimson Noir',
                              style: TextStyle(
                                fontFamily: CN.faFont,
                                fontSize: 42,
                                fontWeight: FontWeight.w800,
                                color: CN.pearl,
                                letterSpacing: 1.2,
                                shadows: [Shadow(color: CN.obsidian, blurRadius: 12)],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  Opacity(
                    opacity: sub,
                    child: Transform.translate(
                      offset: Offset(0, 10 * (1 - sub)),
                      child: Column(
                        children: [
                          const Text(
                            '紅 · 夜',
                            textDirection: TextDirection.ltr,
                            style: TextStyle(fontFamily: CN.jaFont, fontSize: 18, color: CN.gold, letterSpacing: 8),
                          ),
                          const SizedBox(height: 6),
                          Text('مترجم ژاپنی ⇄ فارسی', style: TextStyle(fontSize: 14, color: CN.pearlDim)),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    ).animate().fadeIn(duration: 200.ms);
  }
}

class _BrushPainter extends CustomPainter {
  _BrushPainter(this.progress, this.splash);
  final double progress;
  final double splash;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0) return;
    final r = math.Random(42);
    final w = size.width;
    final h = size.height;
    final cy = h * 0.52;
    final thick = h * 0.42;
    const steps = 60;
    final top = <Offset>[];
    final bottom = <Offset>[];
    for (var i = 0; i <= steps; i++) {
      final f = i / steps;
      final x = -10 + (w + 20) * f;
      // taper at both ends, slight upward arc like a real stroke
      final taper = math.sin(math.pi * math.min(1, f * 1.15 + 0.05)).clamp(0.15, 1.0);
      final arc = -h * 0.06 * math.sin(math.pi * f);
      final half = thick / 2 * taper;
      top.add(Offset(x, cy + arc - half + (r.nextDouble() - 0.5) * 6));
      bottom.add(Offset(x, cy + arc + half + (r.nextDouble() - 0.5) * 8));
    }
    final path = Path()..moveTo(top.first.dx, top.first.dy);
    for (final p in top.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    for (final p in bottom.reversed) {
      path.lineTo(p.dx, p.dy);
    }
    path.close();

    canvas.save();
    canvas.clipRect(Rect.fromLTWH(-10, 0, (w + 20) * progress, h));
    canvas.drawPath(
      path,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xCCE65B66), CN.crimson, Color(0xE6E65B66)],
        ).createShader(Offset.zero & size),
    );
    // dry-brush streaks
    final streak = Paint()
      ..color = CN.obsidian.withValues(alpha: 0.35)
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;
    for (var k = 0; k < 7; k++) {
      final y = cy - thick * 0.35 + k * thick * 0.11 + (r.nextDouble() - 0.5) * 3;
      final start = w * (0.25 + r.nextDouble() * 0.4);
      canvas.drawLine(Offset(start, y), Offset(w + 10, y + (r.nextDouble() - 0.5) * 4), streak);
    }
    canvas.restore();

    // the leading bristle edge glows
    if (progress < 1) {
      final x = -10 + (w + 20) * progress;
      canvas.drawCircle(
        Offset(x, cy),
        thick * 0.45,
        Paint()
          ..color = CN.crimson.withValues(alpha: 0.5)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
      );
    }

    // ink splatter at the end of the stroke
    if (splash > 0) {
      final sr = math.Random(9);
      for (var i = 0; i < 9; i++) {
        final dx = w * (0.82 + sr.nextDouble() * 0.2);
        final dy = cy + (sr.nextDouble() - 0.5) * h * 0.9;
        final rad = (1.5 + sr.nextDouble() * 4) * Curves.easeOutBack.transform(splash);
        canvas.drawCircle(Offset(dx, dy), math.max(0, rad), Paint()..color = CN.crimson.withValues(alpha: 0.85));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _BrushPainter old) => old.progress != progress || old.splash != splash;
}
