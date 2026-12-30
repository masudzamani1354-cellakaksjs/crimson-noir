import 'dart:math' as math;

import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../api/api_errors.dart';
import '../connectivity/connectivity_service.dart';
import '../services.dart';
import '../mode/app_side.dart';
import 'ruby_label.dart';

extension Stagger on Widget {
  /// Staggered entrance: fade + short rise (no scale, so tap targets keep their size), delayed by [index] × the
  /// motion system's step (capped, so long lists never wait). Items past the first screenful ([index] ≥ 16) appear
  /// as they are — they are built while scrolling and must not replay an entrance. Plain under reduced motion.
  Widget stagger(int index, {int? stepMs, int baseMs = 0}) {
    if (index >= 16) return this;
    return MotionGate(
      animate: (w) => w
          .animate(delay: (baseMs + math.min(index * (stepMs ?? CNMotion.staggerStepMs), CNMotion.staggerMaxMs)).ms)
          .fadeIn(duration: CNMotion.medium, curve: CNMotion.standard)
          .moveY(begin: 14, end: 0, duration: CNMotion.medium + const Duration(milliseconds: 80), curve: CNMotion.enter),
      child: this,
    );
  }

  /// A looping (repeating) decoration, isolated in its own layer so it does not repaint its
  /// neighbours, and switched off entirely under reduced motion.
  Widget loop(Widget Function(Widget child) animate) => MotionGate(animate: animate, isolate: true, child: this);

  /// Its own layer: a repeating effect on this widget repaints only this layer, not the card (and its blurred
  /// shadows) around it. Append at the end of a looping `.animate(onPlay: (c) => loopFew(c))` chain.
  Widget isolated() => RepaintBoundary(child: this);

  /// Press feedback: shrinks a touch while a finger is down and springs back on release ([PressScale]).
  Widget pressable({double scale = 0.96}) => PressScale(scale: scale, child: this);
}

/// Press feedback for anything tappable: scales to [scale] while a pointer is down (100 ms) and springs back on
/// release. Listens to raw pointers, so it never competes with the child's own tap / long-press handling. No
/// animation under reduced motion.
class PressScale extends StatefulWidget {
  const PressScale({super.key, required this.child, this.scale = 0.96, this.enabled = true});
  final Widget child;
  final double scale;
  final bool enabled;
  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: CNMotion.instant, reverseDuration: CNMotion.medium);
  late final Animation<double> _s = Tween<double>(begin: 1, end: widget.scale).animate(CurvedAnimation(parent: _c, curve: CNMotion.standard, reverseCurve: CNMotion.spring.flipped));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Offset? _start;

  void _down(PointerDownEvent e) {
    _start = e.position;
    if (widget.enabled && !CN.reduceMotion(context)) _c.forward();
  }

  // a drag (scrolling the list under the finger) is not a press
  void _move(PointerMoveEvent e) {
    if (_start != null && (e.position - _start!).distance > kTouchSlop) {
      _start = null;
      _up();
    }
  }

  void _up([PointerEvent? _]) {
    if (_c.value > 0 || _c.isAnimating) _c.reverse();
  }

  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: _down,
        onPointerMove: _move,
        onPointerUp: _up,
        onPointerCancel: _up,
        child: ScaleTransition(scale: _s, child: widget.child),
      );
}

/// A determinate progress bar that glides to each new value (and fills in from zero when it first appears) with
/// the motion system's timing; the same look as LinearProgressIndicator. Instant under reduced motion.
class CNProgress extends StatelessWidget {
  const CNProgress({super.key, required this.value, this.minHeight, this.color, this.backgroundColor, this.borderRadius = BorderRadius.zero});
  final double value;
  final double? minHeight;
  final Color? color, backgroundColor;
  final BorderRadiusGeometry borderRadius;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: value.isFinite ? value.clamp(0.0, 1.0) : 0.0),
        duration: CNMotion.of(context, CNMotion.long),
        curve: CNMotion.standard,
        builder: (context, v, _) => LinearProgressIndicator(value: v, minHeight: minHeight, color: color, backgroundColor: backgroundColor, borderRadius: borderRadius),
      );
}

/// A number that counts up to [value] (scores, percentages, XP). [format] turns the running integer into text (e.g.
/// Persian digits + «٪»). Instant under reduced motion; screen readers get the final value.
class CNCountUp extends StatelessWidget {
  const CNCountUp({super.key, required this.value, required this.format, this.style, this.duration});
  final int value;
  final String Function(int v) format;
  final TextStyle? style;
  final Duration? duration;
  @override
  Widget build(BuildContext context) => Semantics(
        label: format(value),
        excludeSemantics: true,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: value.toDouble()),
          duration: CNMotion.of(context, duration ?? const Duration(milliseconds: 900)),
          curve: CNMotion.standard,
          builder: (context, v, _) => Text(format(v.round()), style: style),
        ),
      );
}

/// Runs [animate] on [child] unless the OS asks for reduced motion
/// (MediaQuery.disableAnimations), in which case the child is shown as-is.
class MotionGate extends StatelessWidget {
  const MotionGate({super.key, required this.animate, required this.child, this.isolate = false});
  final Widget Function(Widget child) animate;
  final Widget child;
  final bool isolate;
  @override
  Widget build(BuildContext context) {
    if (CN.reduceMotion(context)) return child;
    final a = animate(child);
    return isolate ? RepaintBoundary(child: a) : a;
  }
}

/// Repeats a decorative loop [times] cycles and then rests (perf 2026-12-31: on Windows idle screens kept drawing
/// 25–40 frames a second because pulsing badges, breathing icons and the translate button's glow looped forever).
/// With [reverse] a cycle is there and back and the loop rests on its start state, or on its end state with
/// [restAtEnd] (e.g. a badge that fades 0.65 → 1 rests fully visible). Use in `.animate(onPlay: (c) => loopFew(c))`.
TickerFuture loopFew(AnimationController c, {bool reverse = false, int times = CNMotion.loopTimes, bool restAtEnd = false}) {
  final n = reverse ? math.max(1, times * 2 - (restAtEnd ? 1 : 0)) : math.max(1, times);
  return c.repeat(reverse: reverse, count: n);
}

/// Brand loading indicator: three ink drops that rise and glow in turn (crimson → gold → pearl).
/// Use instead of a plain CircularProgressIndicator.
class CNLoader extends StatefulWidget {
  const CNLoader({super.key, this.size = 18, this.color});
  /// Height of the indicator; the width is about 2.6×.
  final double size;
  /// Single colour override (e.g. pearl inside a crimson button).
  final Color? color;
  @override
  State<CNLoader> createState() => _CNLoaderState();
}

class _CNLoaderState extends State<CNLoader> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
  bool _reduce = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduce = CN.reduceMotion(context);
    if (_reduce) {
      _c.stop();
      _c.value = 0.5;
    } else if (!_c.isAnimating) {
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
    final s = widget.size;
    final colors = widget.color != null ? [widget.color!, widget.color!, widget.color!] : (CN.spectrum != null ? [CN.spectrum![0], CN.spectrum![2], CN.spectrum![4]] : [CN.primary, CN.accent, CN.text]);
    return Semantics(
      label: tr('در حال بارگذاری', '読みこみ中'),
      child: RepaintBoundary(
        child: SizedBox(
          width: s * 2.6,
          height: s,
          child: AnimatedBuilder(
            animation: _c,
            builder: (context, _) => Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              textDirection: TextDirection.ltr,
              children: [
                for (var i = 0; i < 3; i++)
                  () {
                    final ph = ((_c.value - i * 0.18) % 1.0);
                    final k = _reduce ? 0.5 : math.max(0.0, math.sin(ph * math.pi * 2));
                    final d = s * (0.42 + 0.2 * k);
                    return Transform.translate(
                      offset: Offset(0, -s * 0.22 * k),
                      child: Container(
                        width: d,
                        height: d,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: colors[i].withValues(alpha: 0.55 + 0.45 * k),
                          boxShadow: [BoxShadow(color: colors[i].withValues(alpha: 0.45 * k), blurRadius: 8 * k)],
                        ),
                      ),
                    );
                  }(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

void showCnSnack(BuildContext context, String text, {IconData icon = Icons.check_circle_outline, Color? color}) {
  final m = ScaffoldMessenger.maybeOf(context);
  if (m == null) return;
  m.hideCurrentSnackBar();
  m.showSnackBar(
    SnackBar(
      duration: const Duration(seconds: 3),
      content: Row(
        children: [
          Icon(icon, color: color ?? CN.accent, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Text(text)),
        ],
      ),
    ),
  );
}

/// Copy button with a morphing check-mark confirmation and haptic tick.
class CopyButton extends StatefulWidget {
  const CopyButton({super.key, required this.text, required this.label, this.compact = false});
  final String text;
  final String label;
  final bool compact;
  @override
  State<CopyButton> createState() => _CopyButtonState();
}

class _CopyButtonState extends State<CopyButton> {
  bool _done = false;

  Future<void> _copy() async {
    if (widget.text.trim().isEmpty) {
      showCnSnack(context, tr('چیزی برای کپی نیست', 'コピーするものがありません'), icon: Icons.info_outline);
      return;
    }
    await Clipboard.setData(ClipboardData(text: widget.text));
    Haptics.light();
    if (!mounted) return;
    setState(() => _done = true);
    showCnSnack(context, tr('${widget.label} کپی شد', '${widget.label}をコピーしました'));
    await Future<void>.delayed(const Duration(milliseconds: 1600));
    if (mounted) setState(() => _done = false);
  }

  @override
  Widget build(BuildContext context) {
    final icon = AnimatedSwitcher(
      duration: CN.fast,
      transitionBuilder: (c, a) => ScaleTransition(
        scale: a,
        child: FadeTransition(opacity: a, child: c),
      ),
      child: Icon(
        _done ? Icons.check_rounded : Icons.copy_rounded,
        key: ValueKey(_done),
        size: 16,
        color: _done ? CN.accent : CN.textDim,
      ),
    );
    return Tooltip(
      message: tr('کپی ${widget.label}', '${widget.label}をコピー'),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: _copy,
        // the chip stays small; its tap area is the 48 dp the Android guideline asks for
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: 48, minHeight: 48),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: AnimatedContainer(
          duration: CN.fast,
          padding: EdgeInsets.symmetric(horizontal: widget.compact ? 8 : 10, vertical: 6),
          decoration: BoxDecoration(
            color: _done ? CN.accent.withValues(alpha: 0.12) : CN.bg.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: _done ? CN.accent.withValues(alpha: 0.5) : CN.line),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              icon,
              if (!widget.compact) ...[
                SizedBox(width: 6),
                Text(
                  widget.label,
                  style: TextStyle(fontSize: 12, color: CN.textDim, fontWeight: FontWeight.w600),
                ),
              ],
            ],
          ),
        ),
          ),
        ),
      ),
    );
  }
}

/// Collapsible card with a lettered badge, smooth size animation and rotating chevron.
class CollapsibleSection extends StatefulWidget {
  const CollapsibleSection({
    super.key,
    required this.title,
    required this.child,
    this.letter,
    this.subtitle,
    this.initiallyExpanded = true,
    this.accent,
    this.actions = const [],
    this.expanded,
    this.onToggle,
  });
  final String title;
  final String? letter;
  final String? subtitle;
  final Widget child;
  final bool initiallyExpanded;
  final Color? accent;
  final List<Widget> actions;

  /// Optional external control.
  final bool? expanded;
  final ValueChanged<bool>? onToggle;

  @override
  State<CollapsibleSection> createState() => _CollapsibleSectionState();
}

class _CollapsibleSectionState extends State<CollapsibleSection> {
  Color get _accent => widget.accent ?? CN.primary;
  late bool _open = widget.expanded ?? widget.initiallyExpanded;

  @override
  void didUpdateWidget(covariant CollapsibleSection old) {
    super.didUpdateWidget(old);
    if (widget.expanded != null && widget.expanded != _open) _open = widget.expanded!;
  }

  void _toggle() {
    Haptics.tap();
    setState(() => _open = !_open);
    widget.onToggle?.call(_open);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: CN.medium,
      curve: Curves.easeOutCubic,
      decoration: CN.card(border: _open ? _accent.withValues(alpha: 0.35) : CN.line, glow: _open ? _accent : null),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: _toggle,
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 10, 12),
                child: Row(
                  children: [
                    if (widget.letter != null)
                      AnimatedContainer(
                        duration: CN.medium,
                        width: 30,
                        height: 30,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _open ? _accent : _accent.withValues(alpha: 0.14),
                        ),
                        child: Text(
                          widget.letter!,
                          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: _open ? CN.on(_accent) : _accent),
                        ),
                      ),
                    if (widget.letter != null) const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          RubyLabel(widget.title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                          if (widget.subtitle != null)
                            RubyLabel(widget.subtitle!, style: TextStyle(fontSize: 11.5, color: CN.textFaint)),
                        ],
                      ),
                    ),
                    ...widget.actions.map((a) => Padding(padding: const EdgeInsetsDirectional.only(end: 6), child: a)),
                    AnimatedRotation(
                      turns: _open ? 0.5 : 0,
                      duration: CN.medium,
                      curve: Curves.easeOutBack,
                      child: Icon(Icons.keyboard_arrow_down_rounded, color: CN.textDim),
                    ),
                  ],
                ),
              ),
            ),
            AnimatedSize(
              duration: CN.medium,
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: _open
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      child: widget.child.animate().fadeIn(duration: 300.ms).slideY(begin: -0.04, end: 0),
                    )
                  : const SizedBox(width: double.infinity),
            ),
          ],
        ),
      ),
    );
  }
}

/// The signature crimson translate button: breathing glow, press-scale, loading morph.
class PulseButton extends StatefulWidget {
  const PulseButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.loading = false,
    this.icon = Icons.translate_rounded,
  });
  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final IconData icon;
  @override
  State<PulseButton> createState() => _PulseButtonState();
}

class _PulseButtonState extends State<PulseButton> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));
  bool _down = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync(first: true);
  }

  @override
  void didUpdateWidget(PulseButton old) {
    super.didUpdateWidget(old);
    if (old.loading != widget.loading || (old.onPressed == null) != (widget.onPressed == null)) _sync();
  }

  /// While loading the shimmer runs until the answer arrives; otherwise the glow breathes a few times when the
  /// button appears or becomes usable, then rests (an idle translator draws no frames).
  void _sync({bool first = false}) {
    if (CN.reduceMotion(context)) {
      _c.stop();
      _c.value = 0.25;
    } else if (widget.loading) {
      if (!_c.isAnimating) _c.repeat();
    } else if (first ? !_c.isAnimating : true) {
      loopFew(_c);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null && !widget.loading;
    return GestureDetector(
      onTapDown: enabled ? (_) => setState(() => _down = true) : null,
      onTapCancel: () => setState(() => _down = false),
      onTapUp: enabled
          ? (_) {
              setState(() => _down = false);
              Haptics.medium();
              widget.onPressed!();
            }
          : null,
      child: AnimatedScale(
        scale: _down ? 0.95 : 1,
        duration: const Duration(milliseconds: 120),
        // its own layer: the endless pulse repaints the button only, not the page under it (translator: the text
        // field and result cards with their blurred shadows were re-rastered every frame)
        child: RepaintBoundary(
          child: AnimatedBuilder(
          animation: _c,
          builder: (context, child) {
            final t = _c.value;
            final pulse = enabled ? (math.sin(t * 2 * math.pi) + 1) / 2 : 0.0;
            return Stack(
              alignment: Alignment.center,
              children: [
                if (enabled || widget.loading)
                  // glow: one fixed blurred shadow, faded with an opacity layer (a blur whose radius changes every
                  // frame has to be re-rendered every frame; a fixed one is rastered once and cached)
                  Opacity(
                    opacity: 0.35 + 0.65 * pulse,
                    child: _PulseGlow(),
                  ),
                if (enabled || widget.loading)
                  // expanding ring
                  Opacity(
                    opacity: (1 - t) * 0.45,
                    child: Transform.scale(
                      scale: 1 + t * 0.12,
                      child: Container(
                        height: 58,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(color: CN.primary, width: 2),
                        ),
                      ),
                    ),
                  ),
                Container(
                  height: 58,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    gradient: LinearGradient(
                      begin: Alignment(-1 + t * 2, -1),
                      end: Alignment(1 + t * 2, 1),
                      colors: enabled || widget.loading
                          ? [CN.primary, Color.lerp(CN.primary, CN.onPrimary, 0.12)!, CN.primary]
                          : [CN.surface, CN.surface, CN.surface],
                    ),
                  ),
                  child: child,
                ),
              ],
            );
          },
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: AnimatedSwitcher(
              duration: CN.fast,
              child: widget.loading
                  ? Row(
                      key: ValueKey('l'),
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CNLoader(size: 14, color: CN.onPrimary),
                        SizedBox(width: 12),
                        RubyLabel(
                          tr('در حال ترجمه…', '翻訳《ほんやく》中…'),
                          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: CN.onPrimary),
                        ),
                      ],
                    )
                  : Row(
                      key: const ValueKey('i'),
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(widget.icon, color: enabled ? CN.onPrimary : CN.textDisabled),
                        const SizedBox(width: 10),
                        RubyLabel(
                          widget.label,
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16.5,
                            color: enabled ? CN.onPrimary : CN.textDim,
                          ),
                        ),
                      ],
                    ),
              ),
            ),
          ),
        ),
        ),
      ),
    );
  }
}

class _PulseGlow extends StatelessWidget {
  // ignore: prefer_const_constructors_in_immutables
  _PulseGlow();
  @override
  Widget build(BuildContext context) => Container(
        height: 58,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          boxShadow: [BoxShadow(color: CN.primary.withValues(alpha: 0.5), blurRadius: 26, spreadRadius: 2)],
        ),
      );
}

/// Shimmering skeleton line/block (shown while translating).
class Skeleton extends StatelessWidget {
  const Skeleton({super.key, this.height = 14, this.widthFactor = 1, this.radius = 8});
  final double height;
  final double widthFactor;
  final double radius;
  @override
  Widget build(BuildContext context) => FractionallySizedBox(
    alignment: AlignmentDirectional.centerStart,
    widthFactor: widthFactor,
    child: Container(
      height: height,
      margin: const EdgeInsets.symmetric(vertical: 5),
      decoration: BoxDecoration(color: CN.text.withValues(alpha: 0.07), borderRadius: BorderRadius.circular(radius)),
    ),
  ).loop((w) => w.animate(onPlay: (c) => c.repeat()).shimmer(duration: 1300.ms, colors: [Colors.transparent, CN.primary.withValues(alpha: 0.30), CN.accent.withValues(alpha: 0.22), Colors.transparent], angle: math.pi / 8));
}

class SkeletonCard extends StatelessWidget {
  const SkeletonCard({super.key, this.lines = 4, this.title = true});
  final int lines;
  final bool title;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: CN.card(),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title) const Skeleton(height: 18, widthFactor: 0.35, radius: 10),
        const SizedBox(height: 6),
        for (var i = 0; i < lines; i++) Skeleton(widthFactor: i == lines - 1 ? 0.55 : (i.isEven ? 0.95 : 0.82)),
      ],
    ),
  );
}

/// Connectivity dot + label for the app bar. Tap opens Reports.
class NetIndicator extends StatelessWidget {
  const NetIndicator({super.key, this.compact = false});
  final bool compact;

  @override
  Widget build(BuildContext context) {
    if (!AppServices.isReady) return const SizedBox.shrink();
    final c = AppServices.I.connectivity;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final level = c.level;
        final color = switch (level) {
          NetLevel.online => CN.accent,
          NetLevel.checking => CN.textDim,
          NetLevel.unreachable => CN.primary,
          NetLevel.offline => CN.primary,
        };
        final icon = switch (level) {
          NetLevel.online => Icons.cloud_done_rounded,
          NetLevel.checking => Icons.cloud_sync_rounded,
          NetLevel.unreachable => Icons.vpn_lock_rounded,
          NetLevel.offline => Icons.cloud_off_rounded,
        };
        Widget dot = Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color,
            boxShadow: [BoxShadow(color: color, blurRadius: 8)],
          ),
        );
        if (level != NetLevel.online) {
          dot = dot.loop((w) => w.animate(onPlay: (a) => loopFew(a, reverse: true)).fade(begin: 1, end: 0.25, duration: 700.ms));
        }
        return Semantics(
          button: true,
          label: tr('وضعیت اتصال: ${c.labelFa}', '接続の状態：${c.labelFa}'),
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () {
              Haptics.tap();
              context.push('/reports');
            },
            // the pill stays small; the tap area around it is 48 dp high
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
              child: Center(
                widthFactor: 1,
                child: AnimatedContainer(
              duration: CN.medium,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              margin: const EdgeInsetsDirectional.only(end: 8),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: color.withValues(alpha: 0.35)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  dot,
                  const SizedBox(width: 6),
                  Icon(icon, size: 15, color: color),
                  if (!compact) ...[
                    const SizedBox(width: 4),
                    AnimatedSwitcher(
                      duration: CN.fast,
                      child: Text(
                        c.labelFa,
                        key: ValueKey(level),
                        style: TextStyle(fontSize: 11.5, color: color, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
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

/// Error explanation with reason, fix hint and actions.
class ErrorPanel extends StatelessWidget {
  const ErrorPanel({super.key, required this.error, this.onRetry, this.extra});
  final ApiException error;
  final VoidCallback? onRetry;
  final Widget? extra;
  @override
  Widget build(BuildContext context) {
    final k = error.kind;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: CN.card(border: CN.primary.withValues(alpha: 0.5), glow: CN.primary),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.error_outline_rounded,
                color: CN.primary,
              ).loop((w) => w.animate(onPlay: (c) => loopFew(c, reverse: true)).scaleXY(begin: 1, end: 1.12, duration: 900.ms)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  k.titleFa,
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: CN.primaryText),
                ),
              ),
              if (error.httpStatus != null)
                Text('HTTP ${error.httpStatus}', style: TextStyle(fontSize: 11, color: CN.textFaint)),
            ],
          ),
          const SizedBox(height: 8),
          Text(error.displayFa, style: const TextStyle(height: 1.7)),
          if (error.displayFixFa.isNotEmpty) ...[
            const SizedBox(height: 8),
            GoldNote(text: error.displayFixFa, icon: Icons.build_circle_outlined),
          ],
          if (extra != null) ...[const SizedBox(height: 8), extra!],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (onRetry != null)
                FilledButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: Text(tr('تلاش دوباره', 'もう一度')),
                ),
              OutlinedButton.icon(
                onPressed: () => context.push('/reports'),
                icon: const Icon(Icons.monitor_heart_outlined, size: 18),
                label: Text(tr('گزارش‌ها', 'レポート')),
              ),
              if (k == ApiErrorKind.unauthorized ||
                  k == ApiErrorKind.noKey ||
                  k == ApiErrorKind.notConfigured ||
                  k == ApiErrorKind.invalidKey)
                OutlinedButton.icon(
                  onPressed: () => context.push('/settings'),
                  icon: const Icon(Icons.settings_outlined, size: 18),
                  label: Text(tr('تنظیمات', '設定')),
                ),
            ],
          ),
        ],
      ),
    ).animate().fadeIn(duration: 300.ms).shakeX(hz: 3, amount: 3, duration: 400.ms);
  }
}

/// Champagne-gold note for tips / special info (used sparingly).
class GoldNote extends StatelessWidget {
  const GoldNote({super.key, required this.text, this.icon = Icons.lightbulb_outline_rounded, this.title});
  final String text;
  final String? title;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(
      color: CN.accent.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: CN.accent.withValues(alpha: 0.3)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: CN.accent, size: 18),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (title != null)
                RubyLabel(
                  title!,
                  style: TextStyle(color: CN.accent, fontWeight: FontWeight.w700, fontSize: 13),
                ),
              RubyLabel(text, style: TextStyle(color: CN.text.withValues(alpha: 0.9), fontSize: 13, height: 1.7)),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Crimson-tinted warning note (QA warnings, failed chunks).
class WarnNote extends StatelessWidget {
  const WarnNote({super.key, required this.text, this.icon = Icons.warning_amber_rounded});
  final String text;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(
      color: CN.primary.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: CN.primary.withValues(alpha: 0.35)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: CN.primary, size: 18),
        const SizedBox(width: 8),
        Expanded(child: RubyLabel(text, style: const TextStyle(fontSize: 13, height: 1.7))),
      ],
    ),
  );
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.subtitle, this.action});
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 64,
            color: CN.primary.withValues(alpha: 0.7),
          ).loop((w) => w.animate(onPlay: (c) => loopFew(c, reverse: true)).moveY(begin: -4, end: 4, duration: 1600.ms, curve: Curves.easeInOut)),
          const SizedBox(height: 16),
          RubyLabel(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 6),
            RubyLabel(
              subtitle!,
              textAlign: TextAlign.center,
              style: TextStyle(color: CN.textDim),
            ),
          ],
          if (action != null) ...[const SizedBox(height: 18), action!],
        ],
      ),
    ).animate().fadeIn(duration: 400.ms).scaleXY(begin: 0.95, end: 1),
  );
}

/// «جدید» / 「新」 on a feature's Home tile or Academy card (SideFeature.isNew). Static: no repeating animation.
class FeatureNewBadge extends StatelessWidget {
  const FeatureNewBadge({super.key, this.ja = false});
  final bool ja;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(color: CN.accent.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(8), border: Border.all(color: CN.accent.withValues(alpha: 0.55))),
        child: Text(ja ? '新' : 'جدید', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: CN.accentText, fontFamilyFallback: const [CN.jaFont, 'Noto Sans JP'])),
      );
}

/// Card that scales slightly while pressed.
class PressableCard extends StatefulWidget {
  const PressableCard({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.padding = const EdgeInsets.all(16),
    this.border,
    this.glow,
  });
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final EdgeInsetsGeometry padding;
  final Color? border;
  final Color? glow;
  @override
  State<PressableCard> createState() => _PressableCardState();
}

class _PressableCardState extends State<PressableCard> {
  @override
  Widget build(BuildContext context) => PressScale(
    scale: 0.97,
    enabled: widget.onTap != null || widget.onLongPress != null,
    child: Container(
      decoration: CN.card(border: widget.border, glow: widget.glow),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: widget.onTap == null
              ? null
              : () {
                  Haptics.tap();
                  widget.onTap!();
                },
          onLongPress: widget.onLongPress,
          child: Padding(padding: widget.padding, child: widget.child),
        ),
      ),
    ),
  );
}

/// Small label chip ("cached", model name …).
class TagChip extends StatelessWidget {
  const TagChip(this.text, {super.key, this.color, this.icon});
  final String text;
  final Color? color;
  final IconData? icon;
  @override
  Widget build(BuildContext context) {
    final c = color ?? CN.textDim;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 12, color: c), const SizedBox(width: 4)],
          Flexible(
            child: Text(
              kanaOnly(text), // too small for furigana: readings only
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: c, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

/// Digits for display in the current side's UI: Persian digits on the Persian-speaker side,
/// plain ASCII digits on the Japanese-speaker side (Japanese UI never shows ۰–۹).
String faDigits(Object n) => isJaSide ? n.toString() : faDigitsAlways(n);

/// Persian digits whatever the side (for Persian content that teaches Persian numerals).
String faDigitsAlways(Object n) {
  const fa = '۰۱۲۳۴۵۶۷۸۹';
  return n.toString().replaceAllMapped(RegExp(r'\d'), (m) => fa[int.parse(m[0]!)]);
}

String faTime(DateTime t) {
  final now = DateTime.now();
  final hh = t.hour.toString().padLeft(2, '0');
  final mm = t.minute.toString().padLeft(2, '0');
  final diff = now.difference(t);
  if (diff.inSeconds < 60 && !diff.isNegative) return tr('همین حالا', 'たった今');
  if (diff.inMinutes < 60 && !diff.isNegative) return tr('${faDigits(diff.inMinutes)} دقیقه پیش', '${diff.inMinutes} 分前');
  final sameDay = now.year == t.year && now.month == t.month && now.day == t.day;
  if (sameDay) return tr('امروز ${faDigits('$hh:$mm')}', '今日 $hh:$mm');
  final y = now.subtract(const Duration(days: 1));
  if (y.year == t.year && y.month == t.month && y.day == t.day) return tr('دیروز ${faDigits('$hh:$mm')}', '昨日 $hh:$mm');
  final stamp = '${t.year}/${t.month.toString().padLeft(2, '0')}/${t.day.toString().padLeft(2, '0')} $hh:$mm';
  return tr(faDigits(stamp), stamp);
}

// =============================================================================================
// Bottom insets (edge-to-edge): system navigation bar + the app's floating nav bar.

/// Height the floating bottom nav bar takes above the system inset (66 bar + 10 margin).
const double kFloatingNavHeight = 76;

/// Marks the subtree drawn under the shell's floating nav bar (every tab and the pages pushed
/// inside a tab). Pages on the root navigator (settings, reports, manga, …) are outside it.
class FloatingNavScope extends InheritedWidget {
  const FloatingNavScope({super.key, required super.child});
  static bool present(BuildContext context) => context.getInheritedWidgetOfExactType<FloatingNavScope>() != null;
  @override
  bool updateShouldNotify(FloatingNavScope oldWidget) => false;
}

/// System bottom inset (gesture bar / 3-button bar) in logical pixels, read from the view so that a
/// SafeArea or Scaffold higher up cannot hide it.
double systemBottomInset(BuildContext context) {
  final view = View.maybeOf(context);
  final fromView = view == null ? 0.0 : view.viewPadding.bottom / view.devicePixelRatio;
  return math.max(fromView, MediaQuery.viewPaddingOf(context).bottom);
}

/// Bottom padding for any scrollable page: system inset + floating nav bar (inside the shell) + [extra].
double cnBottomInset(BuildContext context, {double extra = 16}) {
  final nav = FloatingNavScope.present(context) ? kFloatingNavHeight : 0.0;
  final viaScaffold = MediaQuery.paddingOf(context).bottom; // extendBody already adds the bar here
  return math.max(systemBottomInset(context) + nav, viaScaffold) + extra;
}

/// Page padding with the safe bottom inset.
EdgeInsets cnPagePadding(BuildContext context, {double start = 16, double top = 4, double end = 16, double extra = 16}) =>
    EdgeInsetsDirectional.fromSTEB(start, top, end, cnBottomInset(context, extra: extra)).resolve(Directionality.of(context));

/// Bottom padding for a modal bottom sheet (it is not under the floating nav bar).
double sheetBottomInset(BuildContext context, {double extra = 16}) =>
    systemBottomInset(context) + MediaQuery.viewInsetsOf(context).bottom + extra;

/// Reveals its child like ink running across the page: a soft mask sweeps in the reading
/// direction (right→left for Persian, left→right for Japanese) with a crimson leading edge.
/// Plays once; plain under reduced motion.
class InkReveal extends StatelessWidget {
  const InkReveal({super.key, required this.child, this.delay = Duration.zero, this.duration = const Duration(milliseconds: 950), this.direction});
  final Widget child;
  final Duration delay;
  final Duration duration;
  /// Reading direction; defaults to the ambient Directionality.
  final TextDirection? direction;

  @override
  Widget build(BuildContext context) {
    if (CN.reduceMotion(context)) return child;
    final rtl = (direction ?? Directionality.of(context)) == TextDirection.rtl;
    return child
        .animate(delay: delay)
        .custom(
          duration: duration,
          curve: Curves.easeOutCubic,
          builder: (context, v, w) {
            if (v >= 1) return w;
            return ShaderMask(
              blendMode: BlendMode.modulate,
              shaderCallback: (rect) {
                // the edge travels from -0.15 to 1.15 of the width so the start and end are clean
                final e = -0.15 + v * 1.3;
                final stops = [0.0, (e - 0.12).clamp(0.0, 1.0), e.clamp(0.0, 1.0), (e + 0.02).clamp(0.0, 1.0), 1.0];
                final colors = [CN.text, CN.text, CN.primary, Colors.transparent, Colors.transparent];
                return LinearGradient(
                  begin: rtl ? Alignment.centerRight : Alignment.centerLeft,
                  end: rtl ? Alignment.centerLeft : Alignment.centerRight,
                  colors: colors,
                  stops: stops,
                ).createShader(rect);
              },
              child: w,
            );
          },
        );
  }
}
