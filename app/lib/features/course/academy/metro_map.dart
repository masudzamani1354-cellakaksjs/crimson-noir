// The lesson path as a metro map: each level is a line, each lesson a station.
//   Persian side (learns Japanese): drawn in the manner of a Tokyo subway diagram — lettered line badges, white
//     stations with a thick coloured ring, numbered station codes (N5-03).
//   Japanese side (learns Persian): in the manner of a Tehran metro diagram — numbered lines (1, 2, 3 …), solid
//     stations with a white centre, codes like 1-03.
// Only the general look (coloured lines, round stations, codes) is borrowed; no official logo, sign, typeface or
// map is copied. The map is a lazy list (one row per station) so it scrolls smoothly on old phones, and it does not
// animate when the system asks for reduced motion.
import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../../app/themes/metro_colors.dart';
import '../../../core/widgets/cn_widgets.dart';
import '../course_model.dart';
import '../course_widgets.dart';
import 'lesson_states.dart';


/// Line colour of level [i] for a side ([tokyo] = Persian side).
Color lineColor(int i, {required bool tokyo}) => (tokyo ? MetroColors.tokyo : MetroColors.tehran)[i % (tokyo ? MetroColors.tokyo.length : MetroColors.tehran.length)];

/// What the map needs to know about one lesson.
class StationInfo {
  const StationInfo({required this.lesson, required this.state, required this.no, this.best, this.resumeAt, this.resumeOf});
  final CLesson lesson;
  final StationState state;

  /// Station number on its line (1-based).
  final int no;
  final double? best;

  /// A stopped round: question to continue from (1-based) and its length.
  final int? resumeAt, resumeOf;
}

/// Line badge: Tokyo-like = rounded square with the line id; Tehran-like = circle with the line number.
class LineBadge extends StatelessWidget {
  const LineBadge({super.key, required this.level, required this.tokyo, this.size = 34});
  final CLevel level;
  final bool tokyo;
  final double size;
  @override
  Widget build(BuildContext context) {
    final c = lineColor(level.index, tokyo: tokyo);
    return Container(
      width: tokyo ? null : size,
      height: size,
      constraints: BoxConstraints(minWidth: size),
      padding: tokyo ? const EdgeInsets.symmetric(horizontal: 8) : EdgeInsets.zero,
      alignment: Alignment.center,
      decoration: tokyo
          ? BoxDecoration(color: MetroColors.sign, borderRadius: BorderRadius.circular(size * 0.3), border: Border.all(color: c, width: size * 0.14))
          : BoxDecoration(color: c, shape: BoxShape.circle),
      child: Text(
        tokyo ? level.id : '${level.index + 1}',
        textDirection: TextDirection.ltr,
        style: TextStyle(fontSize: size * 0.4, fontWeight: FontWeight.w900, color: tokyo ? MetroColors.ink : MetroColors.sign, height: 1),
      ),
    );
  }
}

/// Header of one line (level): badge, name, progress. Keeps the key `level-<id>`.
class MetroLineHeader extends StatelessWidget {
  const MetroLineHeader({super.key, required this.level, required this.tokyo, required this.done, required this.total});
  final CLevel level;
  final bool tokyo;
  final int done, total;
  @override
  Widget build(BuildContext context) {
    final fa = tokyo;
    final c = lineColor(level.index, tokyo: tokyo);
    return Container(
      key: Key('level-${level.id}'),
      margin: const EdgeInsets.only(top: 18, bottom: 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(16), border: Border.all(color: c.withValues(alpha: 0.55), width: 1.4)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          LineBadge(level: level, tokyo: tokyo),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              LText(fa ? 'خط ${level.id}' : '${level.index + 1}号線《ごうせん》（${level.id}）', size: 12, weight: FontWeight.w800, color: CN.textDim),
              LText(level.title, size: 16, weight: FontWeight.w900),
            ]),
          ),
          LText(fa ? '${faDigitsAlways(done)}/${faDigitsAlways(total)}' : '$done/$total', size: 12.5, color: CN.textDim),
        ]),
        const SizedBox(height: 8),
        ClipRRect(borderRadius: BorderRadius.circular(4), child: CNProgress(value: total == 0 ? 0 : done / total, minHeight: 6, color: c, backgroundColor: CN.line)),
        if (level.desc.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: LText(level.desc, size: 12, color: CN.textDim, maxLines: 3)),
      ]),
    );
  }
}

class _TrackPainter extends CustomPainter {
  _TrackPainter({required this.color, required this.first, required this.last, required this.dim, required this.markerY});
  final Color color;
  final bool first, last, dim;
  final double markerY;
  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width / 2;
    final p = Paint()
      ..color = dim ? color.withValues(alpha: 0.35) : color
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(x, first ? markerY : 0), Offset(x, last ? markerY : size.height), p);
  }

  @override
  bool shouldRepaint(_TrackPainter o) => o.color != color || o.first != first || o.last != last || o.dim != dim || o.markerY != markerY;
}

/// One station row: the line's track with the station marker, and the lesson card. Keys: `lesson-<id>` on the card,
/// `locked-<id>` on a locked marker, `station-<state>-<id>` on every marker (tests / screen readers).
class MetroStation extends StatelessWidget {
  const MetroStation({super.key, required this.info, required this.tokyo, required this.first, required this.last, required this.current, required this.onTap});
  final StationInfo info;
  final bool tokyo, first, last, current;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fa = tokyo;
    final l = info.lesson;
    final c = lineColor(l.level.index, tokyo: tokyo);
    final locked = info.state == StationState.locked;
    final code = stationCode(tokyoStyle: tokyo, lineIndex: l.level.index, lineId: l.level.id, stationNo: info.no);
    const trackW = 58.0;
    const markerY = 34.0;
    return Semantics(
      label: '${plainLabel(l.title)} — ${plainLabel(stationLabel(info.state, fa: fa))}',
      child: Stack(children: [
        PositionedDirectional(
          start: 0,
          top: 0,
          bottom: 0,
          width: trackW,
          child: CustomPaint(painter: _TrackPainter(color: c, first: first, last: last, dim: locked, markerY: markerY)),
        ),
        PositionedDirectional(start: (trackW - 34) / 2, top: markerY - 17, child: _Marker(info: info, color: c, tokyo: tokyo, current: current)),
        Padding(
          padding: const EdgeInsetsDirectional.only(start: trackW + 4, bottom: 10),
          child: Opacity(
            opacity: locked ? 0.6 : 1,
            child: PressableCard(
              key: Key('lesson-${l.id}'),
              onTap: onTap,
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              border: current ? c : null,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  _Code(code: code, color: c, tokyo: tokyo),
                  const SizedBox(width: 8),
                  Expanded(child: LText(l.title, size: 14.5, weight: FontWeight.w800, maxLines: 2)),
                  if (l.age > 0)
                    Container(
                      margin: const EdgeInsetsDirectional.only(start: 6),
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: l.age >= 18 ? CN.errorText : CN.accentText)),
                      child: Text('${l.age}+', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: l.age >= 18 ? CN.errorText : CN.accentText)),
                    ),
                  if (l.isNew) Padding(padding: const EdgeInsetsDirectional.only(start: 6), child: FeatureNewBadge(ja: !fa)),
                ]),
                const SizedBox(height: 4),
                LText(l.goal, size: 12, color: CN.textDim, maxLines: 2),
                const SizedBox(height: 6),
                Row(children: [
                  _StateChip(state: info.state, color: c, fa: fa),
                  const Spacer(),
                  if (info.best != null) LText(fa ? '${faDigitsAlways((info.best! * 100).round())}٪' : '${(info.best! * 100).round()}%', size: 12, weight: FontWeight.w800, color: CN.success),
                ]),
                if (info.resumeAt != null && info.state == StationState.inProgress)
                  Padding(
                    key: Key('resume-${l.id}'),
                    padding: const EdgeInsets.only(top: 4),
                    child: LText(fa ? 'ادامه از سؤال ${faDigitsAlways(info.resumeAt!)} از ${faDigitsAlways(info.resumeOf!)}' : '${info.resumeOf}問《もん》中《ちゅう》 ${info.resumeAt}問目《もんめ》から続《つづ》ける', size: 12, color: CN.accentText, weight: FontWeight.w700),
                  ),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}

String plainLabel(String s) => s.replaceAllMapped(RegExp(r'《[^》]*》'), (_) => '');

class _Code extends StatelessWidget {
  const _Code({required this.code, required this.color, required this.tokyo});
  final String code;
  final Color color;
  final bool tokyo;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: tokyo
            ? BoxDecoration(color: MetroColors.sign, borderRadius: BorderRadius.circular(6), border: Border.all(color: color, width: 2))
            : BoxDecoration(color: color, borderRadius: BorderRadius.circular(10)),
        child: Text(code, textDirection: TextDirection.ltr, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: tokyo ? MetroColors.ink : MetroColors.sign, height: 1.2)),
      );
}

class _StateChip extends StatelessWidget {
  const _StateChip({required this.state, required this.color, required this.fa});
  final StationState state;
  final Color color;
  final bool fa;
  @override
  Widget build(BuildContext context) {
    final c = switch (state) {
      StationState.locked => CN.textFaint,
      StationState.open => CN.accentText,
      StationState.inProgress => CN.accentText,
      StationState.needsReview => CN.errorText,
      StationState.done => CN.success,
      StationState.mastered => CN.success,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), color: c.withValues(alpha: 0.12)),
      child: LText(stationLabel(state, fa: fa), size: 11.5, weight: FontWeight.w800, color: c),
    );
  }
}

class _Marker extends StatelessWidget {
  const _Marker({required this.info, required this.color, required this.tokyo, required this.current});
  final StationInfo info;
  final Color color;
  final bool tokyo, current;
  @override
  Widget build(BuildContext context) {
    final s = info.state;
    final id = info.lesson.id;
    final filled = s == StationState.done || s == StationState.mastered;
    final ring = s == StationState.locked ? CN.textFaint : (s == StationState.needsReview ? CN.errorText : color);
    final bg = tokyo ? (filled ? color : MetroColors.sign) : (filled || s == StationState.inProgress ? color : MetroColors.sign);
    final fg = filled || (!tokyo && s == StationState.inProgress) ? MetroColors.sign : MetroColors.inkSoft;
    final icon = switch (s) {
      StationState.locked => Icon(Icons.lock_rounded, key: Key('locked-$id'), size: 16, color: CN.textFaint),
      StationState.done => Icon(Icons.check_rounded, size: 18, color: fg),
      StationState.mastered => Icon(Icons.star_rounded, size: 19, color: fg),
      StationState.needsReview => Icon(Icons.refresh_rounded, size: 18, color: CN.errorText),
      StationState.inProgress => Icon(Icons.play_arrow_rounded, size: 18, color: fg),
      StationState.open => Text(tokyo ? faDigitsAlways(info.no) : '${info.no}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: fg)),
    };
    final marker = Container(
      key: Key('station-${s.name}-$id'),
      width: 34,
      height: 34,
      alignment: Alignment.center,
      decoration: BoxDecoration(shape: BoxShape.circle, color: s == StationState.locked ? CN.surfaceHigh : bg, border: Border.all(color: ring, width: tokyo ? 5 : 3)),
      child: tokyo || s == StationState.locked || filled || s == StationState.needsReview || s == StationState.inProgress
          ? icon
          : Container(width: 12, height: 12, decoration: const BoxDecoration(color: MetroColors.sign, shape: BoxShape.circle), child: null),
    );
    if (!current) return marker;
    // "you are here": a glow plus a few rings radiating out when the map appears (then it rests, so it never runs
    // forever, costs nothing while idle, and is off under reduced motion)
    return _StationPulse(
      color: color,
      child: Container(
        key: const Key('station-current'),
        padding: const EdgeInsets.all(0),
        decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: color.withValues(alpha: 0.55), blurRadius: 10, spreadRadius: 2)]),
        child: marker,
      ),
    );
  }
}

class _StationPulse extends StatefulWidget {
  const _StationPulse({required this.color, required this.child});
  final Color color;
  final Widget child;
  @override
  State<_StationPulse> createState() => _StationPulseState();
}

class _StationPulseState extends State<_StationPulse> with SingleTickerProviderStateMixin {
  static const _rings = 3;
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started && !CN.reduceMotion(context)) {
      _started = true;
      _c.repeat(count: _rings);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _PulsePainter(_c, widget.color),
        child: widget.child,
      );
}

class _PulsePainter extends CustomPainter {
  _PulsePainter(this.a, this.color) : super(repaint: a);
  final Animation<double> a;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final t = a.value;
    if (t <= 0 || t >= 1 || a.status == AnimationStatus.completed) return;
    final c = size.center(Offset.zero);
    final r0 = size.shortestSide / 2;
    final e = CNMotion.standard.transform(t);
    canvas.drawCircle(
      c,
      r0 + 12 * e,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3 * (1 - e) + 0.5
        ..color = color.withValues(alpha: 0.6 * (1 - e)),
    );
  }

  @override
  bool shouldRepaint(_PulsePainter o) => o.color != color || o.a != a;
}

/// The whole network at a glance (top of the course): one badge per line with its progress, and the state legend.
class MetroOverview extends StatelessWidget {
  const MetroOverview({super.key, required this.levels, required this.tokyo, required this.progress});
  final List<CLevel> levels;
  final bool tokyo;

  /// level id → (done, total)
  final Map<String, (int, int)> progress;
  @override
  Widget build(BuildContext context) {
    final fa = tokyo;
    return Container(
      key: const Key('metro-overview'),
      padding: const EdgeInsets.all(12),
      decoration: CN.card(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(Icons.subway_rounded, color: CN.accent, size: 20),
          const SizedBox(width: 6),
          Expanded(child: LText(fa ? 'نقشه‌ی مسیر: هر خط یک سطح، هر ایستگاه یک درس' : '路線図《ろせんず》：線《せん》はレベル、駅《えき》はレッスン', size: 13.5, weight: FontWeight.w900)),
          FeatureNewBadge(ja: !fa),
        ]),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final (i, lv) in levels.indexed) ...[
              if (i > 0) Container(width: 18, height: 6, color: lineColor(lv.index, tokyo: tokyo).withValues(alpha: 0.5)),
              Column(children: [
                LineBadge(level: lv, tokyo: tokyo, size: 30),
                const SizedBox(height: 4),
                Text(
                  fa ? '${faDigitsAlways(progress[lv.id]?.$1 ?? 0)}/${faDigitsAlways(progress[lv.id]?.$2 ?? 0)}' : '${progress[lv.id]?.$1 ?? 0}/${progress[lv.id]?.$2 ?? 0}',
                  style: TextStyle(fontSize: 11, color: CN.textDim, fontWeight: FontWeight.w700),
                ),
              ]),
            ],
          ]),
        ),
        const SizedBox(height: 10),
        Wrap(spacing: 10, runSpacing: 4, children: [
          for (final s in StationState.values)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(
                switch (s) {
                  StationState.locked => Icons.lock_rounded,
                  StationState.open => Icons.radio_button_unchecked_rounded,
                  StationState.inProgress => Icons.play_circle_rounded,
                  StationState.needsReview => Icons.refresh_rounded,
                  StationState.done => Icons.check_circle_rounded,
                  StationState.mastered => Icons.star_rounded,
                },
                size: 14,
                color: CN.textDim,
              ),
              const SizedBox(width: 3),
              LText(stationLabel(s, fa: fa), size: 11, color: CN.textDim),
            ]),
        ]),
      ]),
    );
  }
}
