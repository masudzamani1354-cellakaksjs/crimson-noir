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
    this.level = WritingLevel.normal,
    this.coverTemplate = 1,
    this.coverInk = 1,
  });
  final WritingLevel level;

  /// Whole-drawing coverage after alignment (see [LevelParams.coverTemplate] / [LevelParams.coverInk]).
  final double coverTemplate, coverInk;
  bool get coverageOk {
    final lp = LevelParams.of(level);
    return coverTemplate >= lp.coverTemplate && coverInk >= lp.coverInk;
  }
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

  /// Accepted at the chosen level. SHAPE is strict at every level: right stroke count, every stroke's path close
  /// to its KanjiVG stroke (DTW mean, Fréchet leash, Hausdorff, start/end, position, relative length, angle) and
  /// the whole drawing covering the character (no scribble passes). ORDER is lenient: a stroke drawn in the
  /// wrong order is only a note (and costs a few points), never a fail. Direction: one reversed stroke is a
  /// note on آسان; on معمولی / سخت a reversed stroke fails.
  bool get passed {
    final lp = LevelParams.of(level);
    if (!countOk || !coverageOk || score < lp.passScore) return false;
    if (perStroke.any((f) => f.issues.any((i) => i != StrokeIssue.order && i != StrokeIssue.direction))) return false;
    final reversed = perStroke.where((f) => f.issues.contains(StrokeIssue.direction)).length;
    return level == WritingLevel.easy ? reversed <= 1 : reversed == 0;
  }

  /// Wrong order only (shape, count and direction fine): accepted with a note.
  bool get passedWithOrderNote => passed && !orderOk;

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
        out.add('نکته‌ی ترتیب (رد نمی‌شود): خط ${n(i)} را به‌عنوان خط ${n(f.userIndex!)} کشیدید؛ ترتیب درست: ${n(i)}‌اُمین خط.');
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
    if (!coverageOk && countOk) {
      out.add('شکل کلی حرف با الگو جور نیست: بخشی از حرف کشیده نشده یا خطی بیرون از شکل حرف کشیده‌اید.');
    }
    if (out.isEmpty) {
      out.add(
        score >= 90
            ? 'عالی! تعداد، ترتیب، جهت و شکل خط‌ها درست است.'
            : 'تعداد، ترتیب و جهت درست است، ولی خط‌ها لرزان، کمی کج یا کمی جابه‌جا هستند؛ آرام‌تر و صاف‌تر بکشید.',
      );
    }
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

/// Symmetric discrete Hausdorff distance: the largest distance from a point of one polyline to the
/// nearest point of the other.
double hausdorff(List<Offset> a, List<Offset> b) {
  double directed(List<Offset> x, List<Offset> y) {
    var worst = 0.0;
    for (final p in x) {
      var best = double.infinity;
      for (final q in y) {
        final d = (p - q).distanceSquared;
        if (d < best) best = d;
      }
      if (best > worst) worst = best;
    }
    return math.sqrt(worst);
  }

  if (a.isEmpty || b.isEmpty) return kvgSize;
  return math.max(directed(a, b), directed(b, a));
}

/// Discrete Fréchet distance ("dog-leash"): like Hausdorff but the two paths must be walked in order, so
/// a zigzag, a loop or a scribble that happens to stay near the template still gets a long leash.
double frechet(List<Offset> a, List<Offset> b) {
  final n = a.length, m = b.length;
  if (n == 0 || m == 0) return kvgSize;
  var prev = List<double>.filled(m, 0), cur = List<double>.filled(m, 0);
  for (var i = 0; i < n; i++) {
    for (var j = 0; j < m; j++) {
      final d = (a[i] - b[j]).distance;
      if (i == 0 && j == 0) {
        cur[j] = d;
      } else if (i == 0) {
        cur[j] = math.max(cur[j - 1], d);
      } else if (j == 0) {
        cur[j] = math.max(prev[0], d);
      } else {
        cur[j] = math.max(math.min(math.min(prev[j], prev[j - 1]), cur[j - 1]), d);
      }
    }
    final t = prev;
    prev = cur;
    cur = t;
  }
  return prev[m - 1];
}

/// Share of the points of [a] that lie within [radius] of polyline set [b] (point-to-segment distance).
double coverage(Iterable<Offset> a, List<List<Offset>> b, double radius) {
  var n = 0, hit = 0;
  final r2 = radius * radius;
  for (final p in a) {
    n++;
    var ok = false;
    for (final s in b) {
      for (var i = 0; i < s.length && !ok; i++) {
        final q0 = s[i], q1 = i + 1 < s.length ? s[i + 1] : s[i];
        if (_segDist2(p, q0, q1) <= r2) ok = true;
      }
      if (ok) break;
    }
    if (ok) hit++;
  }
  return n == 0 ? 0 : hit / n;
}

double _segDist2(Offset p, Offset a, Offset b) {
  final ab = b - a;
  final l2 = ab.distanceSquared;
  if (l2 == 0) return (p - a).distanceSquared;
  final t = (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / l2).clamp(0.0, 1.0);
  return (p - (a + ab * t)).distanceSquared;
}

/// Tolerance used by [compareStrokes] (KanjiVG units; the box is 109 wide).
/// Writing levels (آسان / معمولی / سخت). معمولی is the default and is strict: wobbly, crooked, too short or
/// misplaced strokes lose points and a sloppy character cannot reach 100.
enum WritingLevel { easy, normal, hard }

class LevelParams {
  const LevelParams({required this.fa, required this.shapeLimit, required this.freeZone, required this.slope, required this.maxShapeLoss, required this.startLimit, required this.lengthRange, required this.perfectZone, this.angleFree = 0, this.angleSlope = 0, this.angleLimit = 0, this.lengthFree = 0, this.lengthSlope = 0, this.reverseRatio = 0.6, this.hausLimit = 0, this.passScore = 50, this.posLimit = 0, required this.frechetLimit, required this.coverRadius, required this.coverTemplate, required this.coverInk});
  final String fa;

  /// Largest discrete Fréchet distance (ordered "leash", KanjiVG units) between a user stroke and its
  /// template stroke. A scribble that wanders near the template still needs a long leash.
  final double frechetLimit;

  /// Whole-drawing coverage after alignment: at least [coverTemplate] of the template's ink must lie within
  /// [coverRadius] of the user's ink, and at least [coverInk] of the user's ink within [coverRadius] of the template.
  final double coverRadius, coverTemplate, coverInk;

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

  /// A stroke counts as drawn backwards when its reversed DTW distance is below this share of the
  /// forward one (and the pen started nearer the template's end). Higher = stricter.
  final double reverseRatio;

  /// Largest allowed gap between the user's stroke and the template stroke at any point (symmetric
  /// Hausdorff distance, KanjiVG units). Catches a hook, tail or bend the template does not have,
  /// which an average distance hides. 0 = off.
  final double hausLimit;

  /// A stroke whose centre is farther than this from the template stroke's centre (after
  /// alignment) is in the wrong place ("start" issue: position). 0 = off.
  final double posLimit;

  /// Minimum score for a pass at this level (also needs the level's required checks, see [StrokeReport.passed]).
  final int passScore;

  // Calibrated on synthetic finger writing (test/stroke_samples.dart) against random scribbles
  // (test/stroke_strict_test.dart): good writing (wobble 1–3, small misplacement) stays well inside, scribbles
  // with the right stroke count measure DTW ≥ 7, Fréchet ≥ 15 and coverage ≤ 0.6 in nearly every case.
  static const easy = LevelParams(fa: 'آسان', shapeLimit: 7, freeZone: 3.5, slope: 12, maxShapeLoss: 0.8, startLimit: 22, lengthRange: (0.6, 1.6), perfectZone: 3.5, angleFree: 8, angleSlope: 30, angleLimit: 22, lengthFree: 0.1, lengthSlope: 1.0, reverseRatio: 0.6, hausLimit: 16, passScore: 55, posLimit: 15, frechetLimit: 14, coverRadius: 7, coverTemplate: 0.8, coverInk: 0.72);
  static const normal = LevelParams(fa: 'معمولی', shapeLimit: 5.5, freeZone: 2.6, slope: 9, maxShapeLoss: 0.9, startLimit: 14, lengthRange: (0.75, 1.35), perfectZone: 2.6, angleFree: 5, angleSlope: 22, angleLimit: 12, lengthFree: 0.08, lengthSlope: 1.6, reverseRatio: 0.75, hausLimit: 11, passScore: 70, posLimit: 10, frechetLimit: 11, coverRadius: 6, coverTemplate: 0.9, coverInk: 0.85);
  static const hard = LevelParams(fa: 'سخت', shapeLimit: 3.6, freeZone: 1.8, slope: 6, maxShapeLoss: 1.0, startLimit: 10, lengthRange: (0.8, 1.25), perfectZone: 1.8, angleFree: 3, angleSlope: 12, angleLimit: 8, lengthFree: 0.05, lengthSlope: 2.5, reverseRatio: 0.9, hausLimit: 8, passScore: 85, posLimit: 6.5, frechetLimit: 8, coverRadius: 5, coverTemplate: 0.95, coverInk: 0.92);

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
  // Sample density follows the stroke length (about one point per 3 units, 24..100 points): a long
  // looping stroke (ぬ, の, あ) sampled with only 32 points cannot be matched precisely even when it is
  // copied perfectly, while a short tick needs no more than that.
  int density(List<Offset> s) => (polylineLength(s) / 3).round().clamp(math.max(samples, 24), 100);
  final tRes = [for (final t in template) resample(t, density(t))];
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
      level: level,
    );
  }
  // Align the user's drawing onto the template's bounds (uniform scale keeps proportions).
  final tb = boundsOf(template.expand((s) => s));
  final ub = boundsOf(userClean.expand((s) => s));
  final tSize = math.max(math.max(tb.width, tb.height), 1.0);
  final uSize = math.max(math.max(ub.width, ub.height), 1.0);
  final scale = tSize / uSize;
  Offset map(Offset p) => tb.center + (p - ub.center) * scale;
  var aligned = [for (final s in userClean) s.map(map).toList()];
  var uRes = [for (final s in aligned) resample(s, density(s))];

  final nT = tRes.length, nU = uRes.length;
  final tLen = [for (final t in template) polylineLength(t)];
  // Lengths on a coarse resampling (10 points): a finger's small wobble does not make a stroke
  // "too long", while a stroke that is really too short / long still is.
  // The number of coarse points follows the template stroke (a short tick gets 3, a long stroke 10).
  int coarseN(int t) => (tLen[t] / 8).round().clamp(3, 10);
  double coarse(List<Offset> s, int n) => polylineLength(resample(s, n));
  final tCoarse = [for (var t = 0; t < template.length; t++) coarse(template[t], coarseN(t))];
  double win(int a, int b) => math.max(8, math.max(a, b) / 4).toDouble();
  late List<List<double>> fwd, rev;
  void distances() {
    fwd = List.generate(nU, (u) => List.generate(nT, (t) => dtwDistance(uRes[u], tRes[t], window: win(uRes[u].length, tRes[t].length).round())));
    rev = List.generate(nU, (u) => List.generate(nT, (t) => dtwDistance(uRes[u].reversed.toList(), tRes[t], window: win(uRes[u].length, tRes[t].length).round())));
  }

  // Assignment: smallest costs first, with a small bias towards the drawing order, so two similar
  // strokes (三, 川, 二) are not swapped by a wobble and then reported as "wrong order".
  final uToT = <int, int>{}, tToU = <int, int>{};
  void assign() {
    uToT.clear();
    tToU.clear();
    final pairs = <(int, int, double)>[];
    for (var u = 0; u < nU; u++) {
      for (var t = 0; t < nT; t++) {
        final expectedT = nU == nT ? u : (u * nT / nU).round();
        final bias = 1.5 * math.min((t - expectedT).abs(), 3);
        pairs.add((u, t, math.min(fwd[u][t], rev[u][t]) + bias));
      }
    }
    pairs.sort((a, b) => a.$3.compareTo(b.$3));
    for (final (u, t, _) in pairs) {
      if (uToT.containsKey(u) || tToU.containsKey(t)) continue;
      uToT[u] = t;
      tToU[t] = u;
    }
  }

  distances();
  assign();

  // Second alignment: least-squares scale + translation over the matched strokes. The bounding
  // box of the first pass is pulled by any single stroke (an overshoot, or one stroke written in the
  // wrong place, which the box then partly "forgives"); the least-squares fit spreads that over all
  // strokes, so a misplaced stroke keeps its offset and is reported.
  if (uToT.length >= 2) {
    final us = <Offset>[], ts = <Offset>[];
    uToT.forEach((u, t) {
      final a = resample(aligned[u], 16);
      us.addAll(rev[u][t] < fwd[u][t] ? a.reversed : a);
      ts.addAll(resample(template[t], 16));
    });
    final cu = us.fold(Offset.zero, (a, b) => a + b) / us.length.toDouble();
    final ct = ts.fold(Offset.zero, (a, b) => a + b) / ts.length.toDouble();
    var num = 0.0, den = 0.0;
    for (var i = 0; i < us.length; i++) {
      final du = us[i] - cu, dt = ts[i] - ct;
      num += du.dx * dt.dx + du.dy * dt.dy;
      den += du.distanceSquared;
    }
    final k = den > 0 ? (num / den).clamp(0.5, 2.0) : 1.0;
    aligned = [for (final s in aligned) s.map((p) => ct + (p - cu) * k).toList()];
    uRes = [for (final s in aligned) resample(s, density(s))];
    distances();
    assign();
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
        r < f * lp.reverseRatio &&
        (us - te).distance + 6 < (us - ts).distance;
    if (reversed) issues.add(StrokeIssue.direction);
    if (!inOrder.contains(t)) issues.add(StrokeIssue.order);
    final d = reversed ? r : f;
    if (d > lp.shapeLimit) issues.add(StrokeIssue.shape);
    // a hook, tail or bend the template lacks (an average distance hides it)
    if (lp.hausLimit > 0 && hausdorff(reversed ? uRes[u].reversed.toList() : uRes[u], tRes[t]) > lp.hausLimit) issues.add(StrokeIssue.shape);
    // the path walked in order (catches zigzags / loops / scribbles that stay near the template)
    if (frechet(reversed ? uRes[u].reversed.toList() : uRes[u], tRes[t]) > lp.frechetLimit) issues.add(StrokeIssue.shape);
    // start and end position (only for strokes long enough to have a direction)
    final ue = uRes[u].last;
    final startOff = reversed ? 0.0 : math.max((us - ts).distance, (ue - te).distance);
    if (lp.startLimit > 0 && !reversed && tLen[t] >= StrokeTolerance.dotLength && startOff > lp.startLimit) issues.add(StrokeIssue.start);
    // position: the stroke's centre against the template stroke's centre
    if (lp.posLimit > 0) {
      Offset centre(List<Offset> ps) => ps.fold(Offset.zero, (a, b) => a + b) / ps.length.toDouble();
      if ((centre(uRes[u]) - centre(tRes[t])).distance > lp.posLimit) issues.add(StrokeIssue.start);
    }
    // relative length (coarse, so wobble does not count here)
    final uCoarse = coarse(uRes[u], coarseN(t));
    final ratio = uCoarse / math.max(tCoarse[t], 1.0);
    if (tLen[t] >= StrokeTolerance.dotLength && (ratio < lp.lengthRange.$1 || ratio > lp.lengthRange.$2)) issues.add(StrokeIssue.length);
    // crooked: the direction of a straight stroke is off
    var angLoss = 0.0;
    final tChord = (te - ts).distance;
    if (lp.angleSlope > 0 && !reversed && tLen[t] >= 20 && tChord / tLen[t] > 0.85) {
      // direction from the mean of the first and last quarter of the points: robust to a hooked
      // start or a small overshoot, which make the end points alone swing by several degrees
      Offset meanOf(Iterable<Offset> ps) => ps.fold(Offset.zero, (a, b) => a + b) / ps.length.toDouble();
      Offset dirOf(List<Offset> ps) {
        final q = math.max(1, ps.length ~/ 4);
        return meanOf(ps.skip(ps.length - q)) - meanOf(ps.take(q));
      }
      final uv = dirOf(uRes[u]), tv = dirOf(tRes[t]);
      if (uv.distance > 1) {
        var ang = (math.atan2(uv.dy, uv.dx) - math.atan2(tv.dy, tv.dx)).abs() * 180 / math.pi;
        if (ang > 180) ang = 360 - ang;
        angLoss = ((ang - lp.angleFree) / lp.angleSlope).clamp(0.0, 0.6);
        if (ang > lp.angleLimit) issues.add(StrokeIssue.shape);
        if (ang > lp.angleFree) imperfect = true;
      }
    }
    // wobble / sloppiness: a shaky stroke's full path is longer than its coarse outline, more so
    // than the template's (whose curves are real)
    // extra path length (KanjiVG units) beyond the coarse outline, compared with the template's,
    // per unit of stroke length with a floor of 30, so a tiny tick is not punished for a 1-unit wiggle
    final wob = ((polylineLength(uRes[u]) - uCoarse) - (tLen[t] - tCoarse[t])) / math.max(tLen[t], 30.0);
    final sizeOff = (ratio - 1).abs() - lp.lengthFree * 2;
    final lenLoss = lp.lengthSlope > 0 ? ((math.max(wob - lp.lengthFree, 0.0) + math.max(sizeOff, 0.0) * 0.5) * lp.lengthSlope).clamp(0.0, 0.6) : 0.0;
    if (lenLoss > 0) imperfect = true;
    if (d > lp.perfectZone) imperfect = true;
    // 100 also needs every point close to the template (no visible wiggle or bump anywhere)
    if (hausdorff(reversed ? uRes[u].reversed.toList() : uRes[u], tRes[t]) > lp.perfectZone + 1.0) imperfect = true;
    feedback.add(StrokeFeedback(templateIndex: t, userIndex: u, issues: issues, distance: d));
    // per-stroke credit
    var c = 1.0;
    if (issues.contains(StrokeIssue.direction)) c -= 0.35;
    if (issues.contains(StrokeIssue.order)) imperfect = true; // order is a note: no points lost, but no 100
    if (issues.contains(StrokeIssue.start)) c -= 0.15;
    if (issues.contains(StrokeIssue.length)) c -= 0.2;
    c -= ((d - lp.freeZone) / lp.slope).clamp(0.0, lp.maxShapeLoss);
    c -= angLoss + lenLoss;
    if (debugStrokeLog != null) debugStrokeLog!('M d=${d.toStringAsFixed(2)} fr=${frechet(reversed ? uRes[u].reversed.toList() : uRes[u], tRes[t]).toStringAsFixed(2)} hs=${hausdorff(uRes[u], tRes[t]).toStringAsFixed(2)} ratio=${ratio.toStringAsFixed(2)}');
    if (debugStrokeLog != null) debugStrokeLog!('t$t u$u d=${d.toStringAsFixed(2)} ratio=${ratio.toStringAsFixed(2)} wob=${wob.toStringAsFixed(3)} ang=$angLoss len=$lenLoss c=${c.toStringAsFixed(2)} $issues');
    good += c.clamp(0.0, 1.0);
  }
  for (var u = 0; u < nU; u++) {
    if (!uToT.containsKey(u)) {
      feedback.add(StrokeFeedback(templateIndex: -1, userIndex: u, issues: {StrokeIssue.extra}, distance: 0));
    }
  }
  final covT = coverage([for (final s in tRes) ...s], aligned, lp.coverRadius);
  final covU = coverage([for (final s in uRes) ...s], template, lp.coverRadius);
  if (debugStrokeLog != null) debugStrokeLog!('G covT=${covT.toStringAsFixed(3)} covU=${covU.toStringAsFixed(3)}');
  final extra = math.max(0, nU - nT);
  var score = (100 * good / math.max(nT, 1) - extra * 8).round().clamp(0, 100).toInt();
  // a full 100 needs every stroke clean, in count and order
  if (score == 100 && (imperfect || nU != nT || feedback.any((f) => !f.ok))) score = 99;
  if (covT < lp.coverTemplate || covU < lp.coverInk) {
    imperfect = true;
    score = math.min(score, lp.passScore - 1); // a drawing that does not cover the character cannot pass
  }
  return StrokeReport(expectedCount: nT, userCount: nU, perStroke: feedback, score: score, alignedUser: aligned, level: level, coverTemplate: covT, coverInk: covU);
}

/// Test hook: receives one line of per-stroke scoring details.
void Function(String)? debugStrokeLog;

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
