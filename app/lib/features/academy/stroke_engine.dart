// Stroke geometry for the writing academy: KanjiVG SVG path parsing, resampling, and comparison of
// the user's finger strokes with the template (count, order, direction, shape).
import 'dart:math' as math;
import 'dart:ui';

/// KanjiVG coordinate space (viewBox 0 0 109 109).
const double kvgSize = 109;

/// Parses SVG path data (M/m, L/l, H/h, V/v, C/c, S/s, Q/q, T/t, Z/z) into a [Path] and a polyline.
class ParsedStroke {
  ParsedStroke(this.path, this.points);
  final Path path;
  final List<Offset> points; // densely sampled polyline in drawing order

  Offset get start => points.first;
  Offset get end => points.last;

  static ParsedStroke parse(String d) {
    final path = Path();
    final pts = <Offset>[];
    final tokens = RegExp(r'[MmLlHhVvCcSsQqTtZz]|-?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?').allMatches(d).map((m) => m[0]!).toList();
    var i = 0;
    var cmd = 'M';
    var cur = Offset.zero, start = Offset.zero;
    Offset? lastCtrl; // for S/T reflection
    String prevCmd = '';
    double num() => double.parse(tokens[i++]);
    bool isCmd(String t) => RegExp(r'^[A-Za-z]$').hasMatch(t);

    void cubic(Offset c1, Offset c2, Offset p) {
      path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p.dx, p.dy);
      const n = 16;
      for (var k = 1; k <= n; k++) {
        final t = k / n, u = 1 - t;
        pts.add(cur * (u * u * u) + c1 * (3 * u * u * t) + c2 * (3 * u * t * t) + p * (t * t * t));
      }
    }

    void quad(Offset c, Offset p) {
      path.quadraticBezierTo(c.dx, c.dy, p.dx, p.dy);
      const n = 12;
      for (var k = 1; k <= n; k++) {
        final t = k / n, u = 1 - t;
        pts.add(cur * (u * u) + c * (2 * u * t) + p * (t * t));
      }
    }

    while (i < tokens.length) {
      if (isCmd(tokens[i])) {
        cmd = tokens[i++];
      } else if (prevCmd == 'M') {
        cmd = 'L';
      } else if (prevCmd == 'm') {
        cmd = 'l';
      }
      final rel = cmd == cmd.toLowerCase();
      Offset o(double x, double y) => rel ? cur + Offset(x, y) : Offset(x, y);
      switch (cmd.toUpperCase()) {
        case 'M':
          cur = o(num(), num());
          start = cur;
          path.moveTo(cur.dx, cur.dy);
          pts.add(cur);
          lastCtrl = null;
        case 'L':
          final p = o(num(), num());
          path.lineTo(p.dx, p.dy);
          pts.add(p);
          cur = p;
          lastCtrl = null;
        case 'H':
          final x = num();
          final p = Offset(rel ? cur.dx + x : x, cur.dy);
          path.lineTo(p.dx, p.dy);
          pts.add(p);
          cur = p;
          lastCtrl = null;
        case 'V':
          final y = num();
          final p = Offset(cur.dx, rel ? cur.dy + y : y);
          path.lineTo(p.dx, p.dy);
          pts.add(p);
          cur = p;
          lastCtrl = null;
        case 'C':
          final c1 = o(num(), num()), c2 = o(num(), num()), p = o(num(), num());
          cubic(c1, c2, p);
          cur = p;
          lastCtrl = c2;
        case 'S':
          final c1 = lastCtrl != null && 'CcSs'.contains(prevCmd) ? cur * 2 - lastCtrl : cur;
          final c2 = o(num(), num()), p = o(num(), num());
          cubic(c1, c2, p);
          cur = p;
          lastCtrl = c2;
        case 'Q':
          final c = o(num(), num()), p = o(num(), num());
          quad(c, p);
          cur = p;
          lastCtrl = c;
        case 'T':
          final c = lastCtrl != null && 'QqTt'.contains(prevCmd) ? cur * 2 - lastCtrl : cur;
          final p = o(num(), num());
          quad(c, p);
          cur = p;
          lastCtrl = c;
        case 'Z':
          path.close();
          pts.add(start);
          cur = start;
          lastCtrl = null;
        default:
          i++; // unknown token: skip
      }
      prevCmd = cmd;
    }
    return ParsedStroke(path, pts);
  }
}

double polylineLength(List<Offset> pts) {
  var l = 0.0;
  for (var i = 1; i < pts.length; i++) {
    l += (pts[i] - pts[i - 1]).distance;
  }
  return l;
}

/// Resamples a polyline to [n] points equally spaced along its length.
List<Offset> resample(List<Offset> pts, [int n = 32]) {
  if (pts.isEmpty) return const [];
  if (pts.length == 1) return List.filled(n, pts.first);
  final total = polylineLength(pts);
  if (total == 0) return List.filled(n, pts.first);
  final step = total / (n - 1);
  final out = <Offset>[pts.first];
  var acc = 0.0;
  var prev = pts.first;
  var i = 1;
  while (i < pts.length && out.length < n) {
    final cur = pts[i];
    final seg = (cur - prev).distance;
    if (acc + seg >= step && seg > 0) {
      final t = (step - acc) / seg;
      final q = Offset.lerp(prev, cur, t)!;
      out.add(q);
      prev = q;
      acc = 0;
    } else {
      acc += seg;
      prev = cur;
      i++;
    }
  }
  while (out.length < n) {
    out.add(pts.last);
  }
  return out;
}

double meanDistance(List<Offset> a, List<Offset> b) {
  var s = 0.0;
  for (var i = 0; i < a.length; i++) {
    s += (a[i] - b[i]).distance;
  }
  return s / a.length;
}

Rect boundsOf(Iterable<Offset> pts) {
  var minX = double.infinity, minY = double.infinity, maxX = -double.infinity, maxY = -double.infinity;
  for (final p in pts) {
    minX = math.min(minX, p.dx);
    minY = math.min(minY, p.dy);
    maxX = math.max(maxX, p.dx);
    maxY = math.max(maxY, p.dy);
  }
  return Rect.fromLTRB(minX, minY, maxX, maxY);
}

enum StrokeIssue { missing, extra, order, direction, shape, start, length }

class StrokeFeedback {
  StrokeFeedback({required this.templateIndex, this.userIndex, required this.issues, required this.distance});

  /// Template stroke (0-based); -1 for an extra user stroke.
  final int templateIndex;
  final int? userIndex;
  final Set<StrokeIssue> issues;
  final double distance; // mean distance in KanjiVG units after alignment
  bool get ok => issues.isEmpty;
}

class StrokeReport {
  StrokeReport({
    required this.expectedCount,
    required this.userCount,
    required this.perStroke,
    required this.score,
    required this.alignedUser,
  });
  final int expectedCount;
  final int userCount;
  final List<StrokeFeedback> perStroke;

  /// 0..100
  final int score;

  /// User strokes mapped into KanjiVG space (after aligning to the template's bounds).
  final List<List<Offset>> alignedUser;

  Iterable<StrokeFeedback> get weak => perStroke.where((f) => !f.ok);
  bool get countOk => expectedCount == userCount;
  bool get orderOk => !perStroke.any((f) => f.issues.contains(StrokeIssue.order));
  bool get directionOk => !perStroke.any((f) => f.issues.contains(StrokeIssue.direction));
  bool get shapeOk => !perStroke.any((f) => f.issues.contains(StrokeIssue.shape));

  /// Persian explanation of the weak points (Persian digits for stroke numbers).
  List<String> explainFa() {
    String n(int i) => _fa('${i + 1}');
    final out = <String>[];
    if (!countOk) {
      out.add(
        userCount < expectedCount
            ? 'تعداد خط‌ها کم است: ${_fa('$userCount')} خط کشیدید، این حرف ${_fa('$expectedCount')} خط دارد.'
            : 'تعداد خط‌ها زیاد است: ${_fa('$userCount')} خط کشیدید، این حرف ${_fa('$expectedCount')} خط دارد (شاید یک خط را با دو حرکت کشیده‌اید).',
      );
    }
    for (final f in perStroke) {
      if (f.templateIndex < 0) continue;
      final i = f.templateIndex;
      if (f.issues.contains(StrokeIssue.missing)) {
        out.add('خط ${n(i)} کشیده نشده یا با خط دیگری قاطی شده است.');
        continue;
      }
      if (f.issues.contains(StrokeIssue.order)) {
        out.add('ترتیب: خط ${n(i)} را به‌عنوان خط ${n(f.userIndex!)} کشیدید؛ باید ${n(i)}‌اُمین خط باشد.');
      }
      if (f.issues.contains(StrokeIssue.direction)) {
        out.add('جهت: خط ${n(i)} برعکس کشیده شده؛ از نقطهٔ قرمزِ شروع به سمت فلش بکشید.');
      } else if (f.issues.contains(StrokeIssue.start)) {
        out.add('شروع خط ${n(i)} از جای درستی نیست؛ از نقطهٔ شروع الگو آغاز کنید.');
      }
      if (f.issues.contains(StrokeIssue.length)) {
        out.add('طول خط ${n(i)} نسبت به بقیه درست نیست (خیلی کوتاه یا خیلی بلند).');
      }
      if (f.issues.contains(StrokeIssue.shape)) {
        out.add('شکل: خط ${n(i)} با الگو فاصله دارد (طول، انحنا یا جای آن را با الگو مقایسه کنید).');
      }
    }
    if (out.isEmpty) out.add('عالی! تعداد، ترتیب، جهت و شکل خط‌ها درست است.');
    return out;
  }
}

String _fa(String s) {
  const fa = '۰۱۲۳۴۵۶۷۸۹';
  return s.replaceAllMapped(RegExp(r'\d'), (m) => fa[int.parse(m[0]!)]);
}

/// Dynamic-time-warping distance between two resampled polylines: the mean distance along the best
/// monotone alignment. Unlike a point-by-point comparison it forgives uneven speed, a slightly
/// longer/shorter stroke and small wobbles, while a different shape or direction still costs a lot.
double dtwDistance(List<Offset> a, List<Offset> b, {int window = 8}) {
  final n = a.length, m = b.length;
  if (n == 0 || m == 0) return kvgSize;
  const inf = double.infinity;
  final cost = List.generate(n + 1, (_) => List<double>.filled(m + 1, inf));
  final steps = List.generate(n + 1, (_) => List<int>.filled(m + 1, 0));
  cost[0][0] = 0;
  final w = math.max(window, (n - m).abs());
  for (var i = 1; i <= n; i++) {
    final centre = (i * m / n).round();
    for (var j = math.max(1, centre - w); j <= math.min(m, centre + w); j++) {
      var best = cost[i - 1][j - 1], len = steps[i - 1][j - 1];
      if (cost[i - 1][j] < best) {
        best = cost[i - 1][j];
        len = steps[i - 1][j];
      }
      if (cost[i][j - 1] < best) {
        best = cost[i][j - 1];
        len = steps[i][j - 1];
      }
      if (best == inf) continue;
      cost[i][j] = best + (a[i - 1] - b[j - 1]).distance;
      steps[i][j] = len + 1;
    }
  }
  final total = cost[n][m];
  if (total == inf) return meanDistance(a, b);
  return total / math.max(steps[n][m], 1);
}

/// Tolerance used by [compareStrokes] (KanjiVG units; the box is 109 wide).
/// Writing levels (آسان / معمولی / سخت). معمولی is the default and is strict: wobbly, crooked, too short or
/// misplaced strokes lose points and a sloppy character cannot reach 100.
enum WritingLevel { easy, normal, hard }

class LevelParams {
  const LevelParams({required this.fa, required this.shapeLimit, required this.freeZone, required this.slope, required this.maxShapeLoss, required this.startLimit, required this.lengthRange, required this.perfectZone, this.angleFree = 0, this.angleSlope = 0, this.angleLimit = 0, this.lengthFree = 0, this.lengthSlope = 0});
  final String fa;

  /// Mean DTW distance (KanjiVG units, box = 109) above which the shape is reported wrong.
  final double shapeLimit;

  /// Distance with full shape credit.
  final double freeZone;

  /// Credit lost per unit of distance beyond [freeZone] (1 / slope).
  final double slope;
  final double maxShapeLoss;

  /// Start / end point farther than this from the template's (after alignment) → "start" issue. 0 = off.
  final double startLimit;

  /// Allowed ratio user length / template length (relative stroke length).
  final (double, double) lengthRange;

  /// 100 is only possible when every stroke is within this distance.
  final double perfectZone;

  /// Direction of a straight stroke (degrees): free up to [angleFree], then 1/[angleSlope] per degree;
  /// beyond [angleLimit] the stroke is "crooked" (shape issue). 0 = off.
  final double angleFree, angleSlope, angleLimit;

  /// Path length vs template (wobble makes a path longer): free up to [lengthFree], then [lengthSlope] per unit.
  final double lengthFree, lengthSlope;

  static const easy = LevelParams(fa: 'آسان', shapeLimit: 22, freeZone: 9, slope: 40, maxShapeLoss: 0.6, startLimit: 0, lengthRange: (0.45, 2.2), perfectZone: 9);
  static const normal = LevelParams(fa: 'معمولی', shapeLimit: 13, freeZone: 3.0, slope: 16, maxShapeLoss: 0.85, startLimit: 16, lengthRange: (0.7, 1.45), perfectZone: 3.0, angleFree: 5, angleSlope: 22, angleLimit: 12, lengthFree: 0.08, lengthSlope: 1.6);
  static const hard = LevelParams(fa: 'سخت', shapeLimit: 9, freeZone: 2.0, slope: 10, maxShapeLoss: 1.0, startLimit: 11, lengthRange: (0.8, 1.25), perfectZone: 2.0, angleFree: 3, angleSlope: 12, angleLimit: 8, lengthFree: 0.05, lengthSlope: 2.5);

  static LevelParams of(WritingLevel l) => switch (l) { WritingLevel.easy => easy, WritingLevel.normal => normal, WritingLevel.hard => hard };
}

class StrokeTolerance {
  /// Mean DTW distance up to which a stroke's shape is accepted (≈20% of the box).
  static const double shapeLimit = 22;

  /// Distance below which a stroke gets full shape credit.
  static const double freeZone = 9;

  /// Strokes shorter than this (dots, ticks) are never judged on direction.
  static const double dotLength = 12;
}

/// Compares user strokes (any coordinate space, e.g. canvas pixels) with template strokes (KanjiVG
/// space). The whole drawing is aligned to the template first (uniform scale + translation), so
/// writing small or off-centre is not punished. Each stroke is compared with DTW over resampled
/// points, with generous thresholds: only a clearly reversed direction, a clearly wrong order, a
/// wrong count or a clearly different shape are reported.
StrokeReport compareStrokes(List<List<Offset>> template, List<List<Offset>> user, {int samples = 32, WritingLevel level = WritingLevel.normal}) {
  final lp = LevelParams.of(level);
  final tRes = [for (final t in template) resample(t, samples)];
  final userClean = user.where((s) => s.isNotEmpty).toList();
  if (userClean.isEmpty) {
    return StrokeReport(
      expectedCount: template.length,
      userCount: 0,
      perStroke: [
        for (var i = 0; i < template.length; i++) StrokeFeedback(templateIndex: i, issues: {StrokeIssue.missing}, distance: kvgSize),
      ],
      score: 0,
      alignedUser: const [],
    );
  }
  // Align the user's drawing onto the template's bounds (uniform scale keeps proportions).
  final tb = boundsOf(template.expand((s) => s));
  final ub = boundsOf(userClean.expand((s) => s));
  final tSize = math.max(math.max(tb.width, tb.height), 1.0);
  final uSize = math.max(math.max(ub.width, ub.height), 1.0);
  final scale = tSize / uSize;
  Offset map(Offset p) => tb.center + (p - ub.center) * scale;
  final aligned = [for (final s in userClean) s.map(map).toList()];
  final uRes = [for (final s in aligned) resample(s, samples)];

  final nT = tRes.length, nU = uRes.length;
  final tLen = [for (final t in template) polylineLength(t)];
  final fwd = List.generate(nU, (u) => List.generate(nT, (t) => dtwDistance(uRes[u], tRes[t])));
  final rev = List.generate(nU, (u) => List.generate(nT, (t) => dtwDistance(uRes[u].reversed.toList(), tRes[t])));

  // Assignment: smallest costs first, with a small bias towards the drawing order, so two similar
  // strokes (三, 川, 二) are not swapped by a wobble and then reported as "wrong order".
  final pairs = <(int, int, double)>[];
  for (var u = 0; u < nU; u++) {
    for (var t = 0; t < nT; t++) {
      final expectedT = nU == nT ? u : (u * nT / nU).round();
      final bias = 3.0 * math.min((t - expectedT).abs(), 3);
      pairs.add((u, t, math.min(fwd[u][t], rev[u][t]) + bias));
    }
  }
  pairs.sort((a, b) => a.$3.compareTo(b.$3));
  final uToT = <int, int>{}, tToU = <int, int>{};
  for (final (u, t, _) in pairs) {
    if (uToT.containsKey(u) || tToU.containsKey(t)) continue;
    uToT[u] = t;
    tToU[t] = u;
  }

  // Order: strokes outside the longest increasing run of template indices (in drawing order) are
  // out of order. One missing stroke therefore does not mark every later stroke as wrong.
  final drawn = [
    for (var u = 0; u < nU; u++)
      if (uToT.containsKey(u)) uToT[u]!,
  ];
  final inOrder = _longestIncreasing(drawn).toSet();

  final feedback = <StrokeFeedback>[];
  var good = 0.0;
  var imperfect = false;
  for (var t = 0; t < nT; t++) {
    final u = tToU[t];
    if (u == null) {
      feedback.add(StrokeFeedback(templateIndex: t, issues: {StrokeIssue.missing}, distance: kvgSize));
      continue;
    }
    final issues = <StrokeIssue>{};
    final f = fwd[u][t], r = rev[u][t];
    final ts = tRes[t].first, te = tRes[t].last, us = uRes[u].first;
    // Reversed only when clearly so: the reversed match is much better AND the pen started near the
    // template's end rather than its start. Dots and tiny ticks are never judged on direction.
    final reversed =
        tLen[t] >= StrokeTolerance.dotLength &&
        (ts - te).distance >= StrokeTolerance.dotLength &&
        r < f * 0.6 &&
        (us - te).distance + 6 < (us - ts).distance;
    if (reversed) issues.add(StrokeIssue.direction);
    if (!inOrder.contains(t)) issues.add(StrokeIssue.order);
    final d = reversed ? r : f;
    if (d > lp.shapeLimit) issues.add(StrokeIssue.shape);
    // start and end position (only for strokes long enough to have a direction)
    final ue = uRes[u].last;
    final startOff = reversed ? 0.0 : math.max((us - ts).distance, (ue - te).distance);
    if (lp.startLimit > 0 && !reversed && tLen[t] >= StrokeTolerance.dotLength && startOff > lp.startLimit) issues.add(StrokeIssue.start);
    // relative length
    final ratio = polylineLength(uRes[u]) / math.max(tLen[t], 1.0);
    if (tLen[t] >= StrokeTolerance.dotLength && (ratio < lp.lengthRange.$1 || ratio > lp.lengthRange.$2)) issues.add(StrokeIssue.length);
    // crooked: the direction of a straight stroke is off
    var angLoss = 0.0;
    final tChord = (te - ts).distance;
    if (lp.angleSlope > 0 && !reversed && tLen[t] >= 20 && tChord / tLen[t] > 0.85) {
      final uv = ue - us, tv = te - ts;
      if (uv.distance > 1) {
        var ang = (math.atan2(uv.dy, uv.dx) - math.atan2(tv.dy, tv.dx)).abs() * 180 / math.pi;
        if (ang > 180) ang = 360 - ang;
        angLoss = ((ang - lp.angleFree) / lp.angleSlope).clamp(0.0, 0.6);
        if (ang > lp.angleLimit) issues.add(StrokeIssue.shape);
        if (ang > lp.angleFree) imperfect = true;
      }
    }
    // wobble / sloppiness: a shaky stroke is longer than the template
    final lenLoss = lp.lengthSlope > 0 ? (((ratio - 1).abs() - lp.lengthFree) * lp.lengthSlope).clamp(0.0, 0.6) : 0.0;
    if (lenLoss > 0) imperfect = true;
    if (d > lp.perfectZone) imperfect = true;
    feedback.add(StrokeFeedback(templateIndex: t, userIndex: u, issues: issues, distance: d));
    // per-stroke credit
    var c = 1.0;
    if (issues.contains(StrokeIssue.direction)) c -= 0.35;
    if (issues.contains(StrokeIssue.order)) c -= 0.25;
    if (issues.contains(StrokeIssue.start)) c -= 0.15;
    if (issues.contains(StrokeIssue.length)) c -= 0.2;
    c -= ((d - lp.freeZone) / lp.slope).clamp(0.0, lp.maxShapeLoss);
    c -= angLoss + lenLoss;
    good += c.clamp(0.0, 1.0);
  }
  for (var u = 0; u < nU; u++) {
    if (!uToT.containsKey(u)) {
      feedback.add(StrokeFeedback(templateIndex: -1, userIndex: u, issues: {StrokeIssue.extra}, distance: 0));
    }
  }
  final extra = math.max(0, nU - nT);
  var score = (100 * good / math.max(nT, 1) - extra * 8).round().clamp(0, 100);
  // a full 100 needs every stroke clean, in count and order
  if (score == 100 && (imperfect || nU != nT || feedback.any((f) => !f.ok))) score = 99;
  return StrokeReport(expectedCount: nT, userCount: nU, perStroke: feedback, score: score, alignedUser: aligned);
}

/// Values of one longest strictly increasing subsequence of [xs].
List<int> _longestIncreasing(List<int> xs) {
  if (xs.isEmpty) return const [];
  final len = List.filled(xs.length, 1), prev = List.filled(xs.length, -1);
  for (var i = 0; i < xs.length; i++) {
    for (var j = 0; j < i; j++) {
      if (xs[j] < xs[i] && len[j] + 1 > len[i]) {
        len[i] = len[j] + 1;
        prev[i] = j;
      }
    }
  }
  var best = 0;
  for (var i = 1; i < xs.length; i++) {
    if (len[i] > len[best]) best = i;
  }
  final out = <int>[];
  for (var i = best; i >= 0; i = prev[i]) {
    out.add(xs[i]);
    if (prev[i] < 0) break;
  }
  return out.reversed.toList();
}
