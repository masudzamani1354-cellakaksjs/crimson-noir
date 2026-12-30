// Motion for the AI helper's chat («هوش مصنوعی» / 「AIアシスタント」): bubbles that slide and fade in, a typing
// indicator, the blinking cursor at the end of a streaming answer, staggered quick-reply chips and a pulsing ring
// around the mic while it listens. Each animation is one controller (or an implicit tween) inside a RepaintBoundary,
// so only that small layer repaints at 60 fps; with the system's "reduce motion" every one of them is static.
import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/theme.dart';

/// A new bubble: fades in while sliding up and in from its own side ([fromEnd]: the user's side), with a slight
/// scale-up. Runs once; [animate] false (old messages, reduce motion) shows the child as it is.
class AiAppear extends StatelessWidget {
  const AiAppear({super.key, required this.child, this.animate = true, this.fromEnd = false, this.delay = Duration.zero});
  final Widget child;
  final bool animate;
  final bool fromEnd;
  final Duration delay;

  static const duration = Duration(milliseconds: 340);

  @override
  Widget build(BuildContext context) {
    if (!animate || CN.reduceMotion(context)) return child;
    final dir = Directionality.of(context) == TextDirection.rtl ? -1.0 : 1.0;
    final dx = (fromEnd ? 18.0 : -18.0) * dir;
    final total = duration + delay;
    final start = delay.inMicroseconds / total.inMicroseconds;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: total,
      curve: Interval(start, 1, curve: Curves.easeOutCubic),
      builder: (context, v, c) => Opacity(
        opacity: v.clamp(0.0, 1.0),
        child: Transform.translate(
          offset: Offset(dx * (1 - v), 12 * (1 - v)),
          child: Transform.scale(scale: 0.96 + 0.04 * v, alignment: fromEnd ? AlignmentDirectional.centerEnd.resolve(Directionality.of(context)) : AlignmentDirectional.centerStart.resolve(Directionality.of(context)), child: c),
        ),
      ),
      child: child,
    );
  }
}

/// Three dots that rise and fade in turn ("the AI is writing").
class AiTypingDots extends StatefulWidget {
  const AiTypingDots({super.key, this.color, this.size = 7});
  final Color? color;
  final double size;
  @override
  State<AiTypingDots> createState() => _AiTypingDotsState();
}

class _AiTypingDotsState extends State<AiTypingDots> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = CN.reduceMotion(context);
    if (reduce && _c.isAnimating) _c.stop();
    if (!reduce && !_started) {
      _started = true;
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? CN.accentText;
    final s = widget.size;
    return RepaintBoundary(
      child: SizedBox(
        key: const Key('assistant-typing-dots'),
        width: s * 5,
        height: s * 2.4,
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) => Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < 3; i++)
                Builder(builder: (context) {
                  // each dot peaks a third of a cycle after the previous one
                  final p = ((_c.value - i * 0.18) % 1.0);
                  // reduce motion: three still, evenly lit dots
                  final up = CN.reduceMotion(context) ? 0.5 : (p < 0.5 ? Curves.easeOut.transform(p * 2) : Curves.easeIn.transform((1 - p) * 2));
                  return Transform.translate(
                    offset: Offset(0, -s * 0.9 * up),
                    child: Opacity(opacity: 0.35 + 0.65 * up, child: Container(width: s, height: s, decoration: BoxDecoration(color: color, shape: BoxShape.circle))),
                  );
                }),
            ],
          ),
        ),
      ),
    );
  }
}

/// The blinking bar at the end of an answer that is still arriving.
class AiStreamCursor extends StatefulWidget {
  const AiStreamCursor({super.key, this.height = 18, this.color});
  final double height;
  final Color? color;
  @override
  State<AiStreamCursor> createState() => _AiStreamCursorState();
}

class _AiStreamCursorState extends State<AiStreamCursor> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 520));
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = CN.reduceMotion(context);
    if (reduce) {
      _c.value = 1;
      _c.stop();
    } else if (!_started) {
      _started = true;
      _c.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: FadeTransition(
          key: const Key('assistant-stream-cursor'),
          opacity: CurvedAnimation(parent: _c, curve: Curves.easeInOut),
          child: Container(width: 2.5, height: widget.height, margin: const EdgeInsets.symmetric(horizontal: 2), decoration: BoxDecoration(color: widget.color ?? CN.accentText, borderRadius: BorderRadius.circular(2))),
        ),
      );
}

/// A chip that pops in [index] steps after the first (staggered quick replies / remember chips).
class AiStagger extends StatelessWidget {
  const AiStagger({super.key, required this.index, required this.child, this.step = const Duration(milliseconds: 60)});
  final int index;
  final Widget child;
  final Duration step;
  @override
  Widget build(BuildContext context) {
    if (CN.reduceMotion(context)) return child;
    const base = Duration(milliseconds: 260);
    final delay = step * index.clamp(0, 8);
    final total = base + delay;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: total,
      curve: Interval(delay.inMicroseconds / total.inMicroseconds, 1, curve: Curves.easeOutBack),
      builder: (context, v, c) => Opacity(opacity: v.clamp(0.0, 1.0), child: Transform.scale(scale: 0.85 + 0.15 * v, child: c)),
      child: child,
    );
  }
}

/// A soft ring that grows and fades around [child] while [active] (the mic while it listens).
class AiPulse extends StatefulWidget {
  const AiPulse({super.key, required this.active, required this.child, this.color, this.size = 44});
  final bool active;
  final Widget child;
  final Color? color;
  final double size;
  @override
  State<AiPulse> createState() => _AiPulseState();
}

class _AiPulseState extends State<AiPulse> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200));

  void _sync() {
    final run = widget.active && !CN.reduceMotion(context);
    if (run && !_c.isAnimating) unawaited(_c.repeat());
    if (!run && _c.isAnimating) {
      _c.stop();
      _c.value = 0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(AiPulse old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? CN.error;
    return Stack(alignment: Alignment.center, clipBehavior: Clip.none, children: [
      if (widget.active)
        RepaintBoundary(
          child: AnimatedBuilder(
            animation: _c,
            builder: (context, _) {
              final v = CN.reduceMotion(context) ? 0.4 : _c.value;
              return IgnorePointer(
                child: Container(
                  key: const Key('assistant-mic-pulse'),
                  width: widget.size * (1 + 0.55 * v),
                  height: widget.size * (1 + 0.55 * v),
                  decoration: BoxDecoration(shape: BoxShape.circle, color: color.withValues(alpha: 0.28 * (1 - v)), border: Border.all(color: color.withValues(alpha: 0.6 * (1 - v)), width: 2)),
                ),
              );
            },
          ),
        ),
      widget.child,
    ]);
  }
}
