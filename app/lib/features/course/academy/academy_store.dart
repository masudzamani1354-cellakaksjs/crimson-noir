// The Academy's own memory on the device (no account, nothing sent anywhere), per side, next to the course's
// (course_store.dart). Its own SQLite file, academy.sqlite:
//   checkpoint — where a practice round or exam stopped (seed + question index), so the learner continues there
//   mistake    — the error notebook: each wrong answer with its reason; it comes back with fresh examples and is
//                "fixed" after two later right answers
//   memory     — two spaced-repetition boxes per item: «تو آزمون بلدم / テストでわかる» (recognised in exercises) and
//                «تو حرف زدن بلدم / 話《はな》すときに使《つか》える» (said aloud or used in the real task)
//   xp         — points, only for real learning (see academy_rules.dart), never taken away
//   real_task  — lessons whose «کار واقعی / 本番《ほんばん》» step was done
//   quest      — the daily 5-minute quest per day
//   game       — each game's own best result (compete only with yourself)
// Settings (goal minutes, badges on/off) are in shared preferences.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../../core/mode/app_side.dart';
import '../../../core/notify/section_notify.dart';

/// Leitner-style spacing in days for box 0..7 (box 0 = due now).
const List<int> kMemoryDays = [0, 1, 2, 4, 7, 15, 30, 60];

class Checkpoint {
  const Checkpoint({required this.lesson, required this.kind, required this.seed, required this.index, required this.right, required this.total, this.marks = ''});
  final String lesson;

  /// 'round1' | 'round2' | 'round3' | 'exam'
  final String kind;
  final int seed;

  /// Questions already answered (the next one to show).
  final int index;
  final int right;
  final int total;

  /// One character per answered question: '1' right, '0' wrong (so a resumed round ends with the exact result).
  final String marks;
}

class Mistake {
  const Mistake({required this.id, required this.item, required this.lesson, required this.type, required this.why, required this.wrong, required this.right, required this.at, required this.wins, required this.resolved, required this.count});
  final int id;
  final String item;
  final String? lesson;
  final String type, why, wrong, right;
  final DateTime at;

  /// Right answers for this item since the mistake (2 = fixed).
  final int wins;
  final bool resolved;

  /// How many times this mistake happened.
  final int count;
}

class ItemMemory {
  const ItemMemory({required this.item, required this.lesson, required this.testBox, required this.testDue, required this.useBox, required this.useDue, required this.seen, required this.msAvg});
  final String item;
  final String? lesson;
  final int testBox, useBox, seen, msAvg;
  final DateTime testDue;

  /// null = never said aloud / used yet.
  final DateTime? useDue;

  /// Known in exercises: right at least twice in a row (box ≥ 2).
  bool get knowsInTest => testBox >= 2;

  /// Can use it when speaking: said / used right at least twice (box ≥ 2).
  bool get canUse => useBox >= 2;
}

class AcademyStore extends ChangeNotifier {
  AcademyStore._(this._db) {
    _db.execute('''
CREATE TABLE IF NOT EXISTS checkpoint(side TEXT NOT NULL, lesson TEXT NOT NULL, kind TEXT NOT NULL, seed INTEGER NOT NULL, idx INTEGER NOT NULL,
  ok INTEGER NOT NULL, n INTEGER NOT NULL, at INTEGER NOT NULL, marks TEXT NOT NULL DEFAULT '', PRIMARY KEY(side, lesson, kind));
CREATE TABLE IF NOT EXISTS mistake(id INTEGER PRIMARY KEY AUTOINCREMENT, side TEXT NOT NULL, item TEXT NOT NULL, lesson TEXT, type TEXT NOT NULL,
  why TEXT NOT NULL, wrong TEXT NOT NULL, right TEXT NOT NULL, at INTEGER NOT NULL, wins INTEGER NOT NULL DEFAULT 0, resolved INTEGER NOT NULL DEFAULT 0,
  cnt INTEGER NOT NULL DEFAULT 1, UNIQUE(side, item, type));
CREATE TABLE IF NOT EXISTS memory(side TEXT NOT NULL, item TEXT NOT NULL, lesson TEXT, test_box INTEGER NOT NULL DEFAULT 0, test_due INTEGER NOT NULL,
  use_box INTEGER NOT NULL DEFAULT 0, use_due INTEGER, seen INTEGER NOT NULL DEFAULT 0, ms_avg INTEGER NOT NULL DEFAULT 0, PRIMARY KEY(side, item));
CREATE TABLE IF NOT EXISTS xp(id INTEGER PRIMARY KEY AUTOINCREMENT, side TEXT NOT NULL, day TEXT NOT NULL, pts INTEGER NOT NULL, reason TEXT NOT NULL, at INTEGER NOT NULL);
CREATE UNIQUE INDEX IF NOT EXISTS xp_reason ON xp(side, reason);
CREATE TABLE IF NOT EXISTS real_task(side TEXT NOT NULL, lesson TEXT NOT NULL, at INTEGER NOT NULL, turns INTEGER NOT NULL, ai INTEGER NOT NULL, PRIMARY KEY(side, lesson));
CREATE TABLE IF NOT EXISTS quest(side TEXT NOT NULL, day TEXT NOT NULL, done INTEGER NOT NULL, words INTEGER NOT NULL, at INTEGER NOT NULL, PRIMARY KEY(side, day));
CREATE TABLE IF NOT EXISTS game(side TEXT NOT NULL, game TEXT NOT NULL, best INTEGER NOT NULL, last INTEGER NOT NULL, plays INTEGER NOT NULL, at INTEGER NOT NULL, PRIMARY KEY(side, game));
''');
  }
  final Database _db;

  static AcademyStore? _i;
  static Future<AcademyStore>? _opening;
  static AcademyStore? get instanceOrNull => _i;

  static Future<AcademyStore> open() async {
    final i = _i;
    if (i != null) return i;
    return _opening ??= () async {
      final dir = await getApplicationSupportDirectory();
      return _i = AcademyStore._(sqlite3.open('${dir.path}/academy.sqlite'));
    }()
        .catchError((Object e) {
      _opening = null;
      throw e;
    });
  }

  @visibleForTesting
  static AcademyStore inMemory() => _i = AcademyStore._(sqlite3.openInMemory());
  @visibleForTesting
  static void debugReset() {
    _i = null;
    _opening = null;
  }

  DateTime Function() clock = DateTime.now;
  int get _now => clock().millisecondsSinceEpoch;
  static String _s(AppSide s) => s.name;
  static String dayKey(DateTime t) => '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';

  void _changed() => notifyListeners();

  // ── checkpoints
  void saveCheckpoint(AppSide side, Checkpoint c) {
    _db.execute('INSERT INTO checkpoint(side, lesson, kind, seed, idx, ok, n, at, marks) VALUES(?,?,?,?,?,?,?,?,?) ON CONFLICT(side, lesson, kind) DO UPDATE SET seed = excluded.seed, idx = excluded.idx, ok = excluded.ok, n = excluded.n, at = excluded.at, marks = excluded.marks',
        [_s(side), c.lesson, c.kind, c.seed, c.index, c.right, c.total, _now, c.marks]);
    _changed();
  }

  void clearCheckpoint(AppSide side, String lesson, String kind) {
    _db.execute('DELETE FROM checkpoint WHERE side = ? AND lesson = ? AND kind = ?', [_s(side), lesson, kind]);
    _changed();
  }

  Checkpoint? checkpoint(AppSide side, String lesson, String kind) {
    final r = _db.select('SELECT * FROM checkpoint WHERE side = ? AND lesson = ? AND kind = ?', [_s(side), lesson, kind]);
    return r.isEmpty ? null : _cp(r.first);
  }

  /// The most recent unfinished checkpoint of a lesson (any kind), if any.
  Checkpoint? lastCheckpoint(AppSide side, String lesson) {
    final r = _db.select('SELECT * FROM checkpoint WHERE side = ? AND lesson = ? ORDER BY at DESC LIMIT 1', [_s(side), lesson]);
    return r.isEmpty ? null : _cp(r.first);
  }

  /// The latest checkpoint of every lesson that has one.
  Map<String, Checkpoint> checkpoints(AppSide side) {
    final out = <String, Checkpoint>{};
    for (final r in _db.select('SELECT * FROM checkpoint WHERE side = ? ORDER BY at', [_s(side)])) {
      out[r['lesson'] as String] = _cp(r);
    }
    return out;
  }

  Set<String> lessonsWithCheckpoint(AppSide side) => {for (final r in _db.select('SELECT DISTINCT lesson FROM checkpoint WHERE side = ?', [_s(side)])) r['lesson'] as String};

  Checkpoint _cp(Row r) => Checkpoint(lesson: r['lesson'] as String, kind: r['kind'] as String, seed: r['seed'] as int, index: r['idx'] as int, right: r['ok'] as int, total: r['n'] as int, marks: r['marks'] as String? ?? '');

  // ── error notebook
  /// Records a wrong answer (one row per item + exercise type; a repeat raises its count and starts it over).
  void addMistake(AppSide side, {required String item, String? lesson, required String type, required String why, required String wrong, required String right}) {
    _db.execute(
        'INSERT INTO mistake(side, item, lesson, type, why, wrong, right, at) VALUES(?,?,?,?,?,?,?,?) '
        'ON CONFLICT(side, item, type) DO UPDATE SET why = excluded.why, wrong = excluded.wrong, right = excluded.right, at = excluded.at, wins = 0, resolved = 0, cnt = cnt + 1',
        [_s(side), item, lesson, type, why, wrong, right, _now]);
    _changed();
  }

  /// A right answer for [item]: open mistakes about it count one win; two wins = fixed. Returns how many were fixed now.
  int winItem(AppSide side, String item) {
    final open = _db.select('SELECT id, wins FROM mistake WHERE side = ? AND item = ? AND resolved = 0', [_s(side), item]);
    var fixed = 0;
    for (final r in open) {
      final w = (r['wins'] as int) + 1;
      _db.execute('UPDATE mistake SET wins = ?, resolved = ? WHERE id = ?', [w, w >= 2 ? 1 : 0, r['id']]);
      if (w >= 2) fixed++;
    }
    if (open.isNotEmpty) _changed();
    return fixed;
  }

  List<Mistake> mistakes(AppSide side, {bool open = true, bool fixed = false}) => [
        for (final r in _db.select(
            'SELECT * FROM mistake WHERE side = ? AND (${[if (open) 'resolved = 0', if (fixed) 'resolved = 1'].join(' OR ').ifEmpty('0')}) ORDER BY resolved, at DESC', [_s(side)]))
          Mistake(
            id: r['id'] as int,
            item: r['item'] as String,
            lesson: r['lesson'] as String?,
            type: r['type'] as String,
            why: r['why'] as String,
            wrong: r['wrong'] as String,
            right: r['right'] as String,
            at: DateTime.fromMillisecondsSinceEpoch(r['at'] as int),
            wins: r['wins'] as int,
            resolved: (r['resolved'] as int) == 1,
            count: r['cnt'] as int,
          ),
      ];

  int openMistakes(AppSide side, {String? lesson}) => _db.select('SELECT count(*) AS n FROM mistake WHERE side = ? AND resolved = 0 ${lesson == null ? '' : 'AND lesson = ?'}', [_s(side), ?lesson]).first['n'] as int;

  Map<String, int> openMistakesByLesson(AppSide side) => {
        for (final r in _db.select('SELECT lesson, count(*) AS n FROM mistake WHERE side = ? AND resolved = 0 AND lesson IS NOT NULL GROUP BY lesson', [_s(side)])) r['lesson'] as String: r['n'] as int,
      };

  void removeMistake(int id) {
    _db.execute('DELETE FROM mistake WHERE id = ?', [id]);
    _changed();
  }

  // ── two-box memory
  /// One answer about [item]. [speaking] = said aloud (or used in the real task): the «use» box; otherwise the «test»
  /// box. Right → next box; wrong → back to box 0 (due again now). Never deletes anything.
  void remember(AppSide side, String item, {String? lesson, required bool correct, required bool speaking, int ms = 0}) {
    final now = clock();
    final r = _db.select('SELECT * FROM memory WHERE side = ? AND item = ?', [_s(side), item]);
    var tb = 0, ub = 0, seen = 0, avg = 0;
    int td = now.millisecondsSinceEpoch;
    int? ud;
    if (r.isNotEmpty) {
      final x = r.first;
      tb = x['test_box'] as int;
      ub = x['use_box'] as int;
      td = x['test_due'] as int;
      ud = x['use_due'] as int?;
      seen = x['seen'] as int;
      avg = x['ms_avg'] as int;
    }
    int due(int box) => now.add(Duration(days: kMemoryDays[box.clamp(0, kMemoryDays.length - 1)])).millisecondsSinceEpoch;
    if (speaking) {
      ub = correct ? (ub + 1).clamp(0, kMemoryDays.length - 1) : 0;
      ud = correct ? due(ub) : now.add(const Duration(minutes: 10)).millisecondsSinceEpoch;
    } else {
      tb = correct ? (tb + 1).clamp(0, kMemoryDays.length - 1) : 0;
      td = correct ? due(tb) : now.add(const Duration(minutes: 10)).millisecondsSinceEpoch;
      if (ms > 0) avg = seen == 0 ? ms : ((avg * 3 + ms) / 4).round();
    }
    seen++;
    _db.execute(
        'INSERT INTO memory(side, item, lesson, test_box, test_due, use_box, use_due, seen, ms_avg) VALUES(?,?,?,?,?,?,?,?,?) '
        'ON CONFLICT(side, item) DO UPDATE SET lesson = coalesce(excluded.lesson, lesson), test_box = excluded.test_box, test_due = excluded.test_due, use_box = excluded.use_box, use_due = excluded.use_due, seen = excluded.seen, ms_avg = excluded.ms_avg',
        [_s(side), item, lesson, tb, td, ub, ud, seen, avg]);
    _changed();
  }

  ItemMemory _mem(Row r) => ItemMemory(
        item: r['item'] as String,
        lesson: r['lesson'] as String?,
        testBox: r['test_box'] as int,
        testDue: DateTime.fromMillisecondsSinceEpoch(r['test_due'] as int),
        useBox: r['use_box'] as int,
        useDue: r['use_due'] == null ? null : DateTime.fromMillisecondsSinceEpoch(r['use_due'] as int),
        seen: r['seen'] as int,
        msAvg: r['ms_avg'] as int,
      );

  ItemMemory? memory(AppSide side, String item) {
    final r = _db.select('SELECT * FROM memory WHERE side = ? AND item = ?', [_s(side), item]);
    return r.isEmpty ? null : _mem(r.first);
  }

  List<ItemMemory> memories(AppSide side) => [for (final r in _db.select('SELECT * FROM memory WHERE side = ?', [_s(side)])) _mem(r)];

  /// Items due for review in exercises (test box) — only items already met at least once.
  List<ItemMemory> dueTest(AppSide side, {int limit = 40}) =>
      [for (final r in _db.select('SELECT * FROM memory WHERE side = ? AND test_due <= ? ORDER BY test_due LIMIT ?', [_s(side), _now, limit])) _mem(r)];

  /// Items known in exercises whose speaking box is due (never said, or due again).
  List<ItemMemory> dueUse(AppSide side, {int limit = 40}) => [
        for (final r in _db.select('SELECT * FROM memory WHERE side = ? AND test_box >= 2 AND (use_due IS NULL OR use_due <= ?) ORDER BY coalesce(use_due, 0) LIMIT ?', [_s(side), _now, limit])) _mem(r),
      ];

  Map<String, int> dueByLesson(AppSide side) => {
        for (final r in _db.select('SELECT lesson, count(*) AS n FROM memory WHERE side = ? AND lesson IS NOT NULL AND test_due <= ? AND seen > 0 AND test_box < 2 GROUP BY lesson', [_s(side), _now]))
          r['lesson'] as String: r['n'] as int,
      };

  // ── points
  /// Adds [pts] once for [reason] (the same reason never pays twice). Returns the points actually added.
  int addXp(AppSide side, int pts, String reason) {
    if (pts <= 0) return 0;
    if (hasXp(side, reason)) return 0;
    _db.execute('INSERT OR IGNORE INTO xp(side, day, pts, reason, at) VALUES(?,?,?,?,?)', [_s(side), dayKey(clock()), pts, reason, _now]);
    _changed();
    unawaited(SectionNotify.I.markStudied(side)); // studied today: the streak reminder stays quiet
    return pts;
  }

  bool hasXp(AppSide side, String reason) => _db.select('SELECT 1 FROM xp WHERE side = ? AND reason = ?', [_s(side), reason]).isNotEmpty;

  int xpTotal(AppSide side) => (_db.select('SELECT coalesce(sum(pts), 0) AS n FROM xp WHERE side = ?', [_s(side)]).first['n'] as num).toInt();

  /// Points between two days (inclusive), by day key.
  int xpBetween(AppSide side, DateTime from, DateTime to) =>
      (_db.select('SELECT coalesce(sum(pts), 0) AS n FROM xp WHERE side = ? AND day >= ? AND day <= ?', [_s(side), dayKey(from), dayKey(to)]).first['n'] as num).toInt();

  Map<String, int> xpByDay(AppSide side, {int days = 14}) {
    final from = clock().subtract(Duration(days: days - 1));
    return {for (final r in _db.select('SELECT day, sum(pts) AS n FROM xp WHERE side = ? AND day >= ? GROUP BY day', [_s(side), dayKey(from)])) r['day'] as String: (r['n'] as num).toInt()};
  }

  int xpCount(AppSide side, String reasonPrefix) => _db.select('SELECT count(*) AS n FROM xp WHERE side = ? AND reason LIKE ?', [_s(side), '$reasonPrefix%']).first['n'] as int;

  // ── real task
  void markRealTask(AppSide side, String lesson, {required int turns, required bool ai}) {
    _db.execute('INSERT INTO real_task(side, lesson, at, turns, ai) VALUES(?,?,?,?,?) ON CONFLICT(side, lesson) DO UPDATE SET at = excluded.at, turns = excluded.turns, ai = excluded.ai',
        [_s(side), lesson, _now, turns, ai ? 1 : 0]);
    _changed();
  }

  Set<String> realTasksDone(AppSide side) => {for (final r in _db.select('SELECT lesson FROM real_task WHERE side = ?', [_s(side)])) r['lesson'] as String};

  // ── daily quest
  void markQuest(AppSide side, {required int words}) {
    _db.execute('INSERT INTO quest(side, day, done, words, at) VALUES(?,?,1,?,?) ON CONFLICT(side, day) DO UPDATE SET done = 1, words = excluded.words, at = excluded.at', [_s(side), dayKey(clock()), words, _now]);
    _changed();
    unawaited(SectionNotify.I.markDone(side, 'quest')); // today's quest reminder is skipped
    unawaited(SectionNotify.I.markStudied(side));
  }

  bool questDoneToday(AppSide side) => _db.select('SELECT 1 FROM quest WHERE side = ? AND day = ? AND done = 1', [_s(side), dayKey(clock())]).isNotEmpty;
  int questsDone(AppSide side) => _db.select('SELECT count(*) AS n FROM quest WHERE side = ? AND done = 1', [_s(side)]).first['n'] as int;

  // ── games (own best only)
  /// Saves a game result; [higherIsBetter] decides what "best" means. Returns true when it is a new best.
  bool saveGame(AppSide side, String game, int result, {bool higherIsBetter = true}) {
    final r = _db.select('SELECT best FROM game WHERE side = ? AND game = ?', [_s(side), game]);
    final old = r.isEmpty ? null : r.first['best'] as int;
    final better = old == null || (higherIsBetter ? result > old : result < old);
    _db.execute('INSERT INTO game(side, game, best, last, plays, at) VALUES(?,?,?,?,1,?) ON CONFLICT(side, game) DO UPDATE SET best = ?, last = excluded.last, plays = plays + 1, at = excluded.at',
        [_s(side), game, result, result, _now, better ? result : old]);
    _changed();
    return better;
  }

  ({int best, int last, int plays})? game(AppSide side, String game) {
    final r = _db.select('SELECT best, last, plays FROM game WHERE side = ? AND game = ?', [_s(side), game]);
    return r.isEmpty ? null : (best: r.first['best'] as int, last: r.first['last'] as int, plays: r.first['plays'] as int);
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

/// Habit settings (per side): daily goal in minutes (5 / 10 / 15 / 30 or any number) and whether badges are shown.
class AcademyPrefs {
  AcademyPrefs._();
  static final ValueNotifier<int> revision = ValueNotifier(0);
  static final Map<AppSide, int> _goal = {};
  static final Map<AppSide, bool> _badges = {};
  static bool _loaded = false;

  static const goals = [5, 10, 15, 30];

  static Future<void> load() async {
    if (_loaded) return;
    try {
      final p = await SharedPreferences.getInstance();
      for (final s in AppSide.values) {
        _goal[s] = p.getInt('academy.goal.${s.name}') ?? 10;
        _badges[s] = p.getBool('academy.badges.${s.name}') ?? true;
      }
    } catch (_) {}
    _loaded = true;
    revision.value++;
  }

  static int goal(AppSide s) => _goal[s] ?? 10;
  static bool badges(AppSide s) => _badges[s] ?? true;

  static Future<void> setGoal(AppSide s, int minutes) async {
    _goal[s] = minutes.clamp(1, 240);
    revision.value++;
    try {
      await (await SharedPreferences.getInstance()).setInt('academy.goal.${s.name}', _goal[s]!);
    } catch (_) {}
  }

  static Future<void> setBadges(AppSide s, bool on) async {
    _badges[s] = on;
    revision.value++;
    try {
      await (await SharedPreferences.getInstance()).setBool('academy.badges.${s.name}', on);
    } catch (_) {}
  }

  @visibleForTesting
  static void debugSet(AppSide s, {int? goal, bool? badges}) {
    if (goal != null) _goal[s] = goal;
    if (badges != null) _badges[s] = badges;
    _loaded = true;
    revision.value++;
  }
}
