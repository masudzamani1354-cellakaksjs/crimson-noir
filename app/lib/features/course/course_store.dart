// The course's memory, per side and kept on the device only (its own SQLite file, like the flashcards):
//   • the age group asked before the course starts (each side separately; changeable in Settings)
//   • every answer: item, exercise type, skill, context (read / heard / spoken / written / timed), right or wrong,
//     response time, how often the item was seen — the raw material of the diagnosis (course_diagnosis.dart)
//   • lessons finished (best quiz score), exam results, study time per day, remedial plans and their state,
//     sentences the user turned into lessons from the translator.
// Words met in lessons go into the app's existing spaced-repetition cards (study/srs.dart), not a second system.
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../core/mode/app_side.dart';

/// Age group (user spec 2026-12-29): under 14 / 14–17 / 18+.
enum AgeGroup { under14, teen, adult }

extension AgeGroupX on AgeGroup {
  /// Highest lesson age this group may open (lesson ages are 0, 14, 18).
  int get maxAge => switch (this) { AgeGroup.under14 => 0, AgeGroup.teen => 14, AgeGroup.adult => 18 };

  /// Sent to the AI helper so its answers on sensitive topics follow the same gate.
  String get apiValue => switch (this) { AgeGroup.under14 => 'u14', AgeGroup.teen => '14-17', AgeGroup.adult => '18+' };
  String label(AppSide s) => switch (this) {
        AgeGroup.under14 => s == AppSide.ja ? '14歳未満' : 'زیر ۱۴ سال',
        AgeGroup.teen => s == AppSide.ja ? '14〜17歳' : '۱۴ تا ۱۷ سال',
        AgeGroup.adult => s == AppSide.ja ? '18歳以上' : '۱۸ سال و بالاتر',
      };
}

class CourseAge {
  CourseAge._();
  static final ValueNotifier<int> revision = ValueNotifier(0);
  static final Map<AppSide, AgeGroup?> _mem = {};
  static bool _loaded = false;

  static Future<void> load() async {
    if (_loaded) return;
    try {
      final p = await SharedPreferences.getInstance();
      for (final s in AppSide.values) {
        final v = p.getString('course.age.${s.name}');
        _mem[s] = v == null ? null : AgeGroup.values.where((a) => a.name == v).firstOrNull;
      }
    } catch (_) {}
    _loaded = true;
  }

  /// null = not asked yet on this side (the course asks before it starts).
  static AgeGroup? of(AppSide s) => _mem[s];

  static Future<void> set(AppSide s, AgeGroup? g) async {
    _mem[s] = g;
    revision.value++;
    try {
      final p = await SharedPreferences.getInstance();
      if (g == null) {
        await p.remove('course.age.${s.name}');
      } else {
        await p.setString('course.age.${s.name}', g.name);
      }
    } catch (_) {}
  }

  /// The age field for /v1/assistant on the current side (null when the user has not chosen yet).
  static String? apiFieldFor(AppSide s) => _mem[s]?.apiValue;

  @visibleForTesting
  static void debugSet(AppSide s, AgeGroup? g) {
    _mem[s] = g;
    _loaded = true;
    revision.value++;
  }
}

/// Where an answer was given: read (seen as text), heard (audio only), spoken (recorded), written (typed / built),
/// timed (under an exam clock).
enum AnsCtx { read, heard, spoken, written, timed }

/// The four skills + grammar and vocabulary.
enum Skill { listening, speaking, reading, writing, grammar, vocab }

class Attempt {
  Attempt({required this.item, required this.type, required this.skill, required this.ctx, required this.correct, required this.ms, required this.at, this.pattern, this.lesson, this.mode = 'lesson'});
  final String item, type;
  final Skill skill;
  final AnsCtx ctx;
  final bool correct;
  final int ms;
  final DateTime at;
  final String? pattern, lesson;

  /// lesson | quiz | exam | placement | review | remedial | final
  final String mode;
}

class ExamResult {
  ExamResult(this.kind, this.ref, this.score, this.total, this.at);
  final String kind, ref;
  final int score, total;
  final DateTime at;
  double get ratio => total == 0 ? 0 : score / total;
}

class CourseStore extends ChangeNotifier {
  CourseStore._(this._db) {
    _db.execute('''
CREATE TABLE IF NOT EXISTS attempt(id INTEGER PRIMARY KEY AUTOINCREMENT, side TEXT NOT NULL, item TEXT NOT NULL, type TEXT NOT NULL,
  skill TEXT NOT NULL, ctx TEXT NOT NULL, correct INTEGER NOT NULL, ms INTEGER NOT NULL, at INTEGER NOT NULL, pattern TEXT, lesson TEXT, mode TEXT NOT NULL);
CREATE INDEX IF NOT EXISTS attempt_item ON attempt(side, item);
CREATE TABLE IF NOT EXISTS lesson_done(side TEXT NOT NULL, lesson TEXT NOT NULL, best REAL NOT NULL, at INTEGER NOT NULL, PRIMARY KEY(side, lesson));
CREATE TABLE IF NOT EXISTS exam(id INTEGER PRIMARY KEY AUTOINCREMENT, side TEXT NOT NULL, kind TEXT NOT NULL, ref TEXT NOT NULL, score INTEGER NOT NULL, total INTEGER NOT NULL, at INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS study_time(side TEXT NOT NULL, day TEXT NOT NULL, seconds INTEGER NOT NULL, PRIMARY KEY(side, day));
CREATE TABLE IF NOT EXISTS remedial(side TEXT NOT NULL, key TEXT NOT NULL, stage INTEGER NOT NULL, status TEXT NOT NULL, at INTEGER NOT NULL, PRIMARY KEY(side, key));
CREATE TABLE IF NOT EXISTS my_lesson(id INTEGER PRIMARY KEY AUTOINCREMENT, side TEXT NOT NULL, src TEXT NOT NULL, translation TEXT NOT NULL, at INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS placement(side TEXT PRIMARY KEY, level INTEGER NOT NULL, at INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS lesson_stage(side TEXT NOT NULL, lesson TEXT NOT NULL, stage INTEGER NOT NULL, at INTEGER NOT NULL, PRIMARY KEY(side, lesson));
''');
  }
  final Database _db;

  static CourseStore? _i;
  static Future<CourseStore>? _opening;
  static CourseStore? get instanceOrNull => _i;

  static Future<CourseStore> open() async {
    final i = _i;
    if (i != null) return i;
    return _opening ??= () async {
      final dir = await getApplicationSupportDirectory();
      return _i = CourseStore._(sqlite3.open('${dir.path}/course.sqlite'));
    }()
        .catchError((Object e) {
      _opening = null;
      throw e;
    });
  }

  @visibleForTesting
  static CourseStore inMemory() => _i = CourseStore._(sqlite3.openInMemory());
  @visibleForTesting
  static void debugReset() {
    _i = null;
    _opening = null;
  }

  DateTime Function() clock = DateTime.now;
  int get _now => clock().millisecondsSinceEpoch;
  static String _s(AppSide s) => s.name;
  static String dayKey(DateTime t) => '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';

  // ── answers
  void log(AppSide side, Attempt a) {
    _db.execute('INSERT INTO attempt(side, item, type, skill, ctx, correct, ms, at, pattern, lesson, mode) VALUES(?,?,?,?,?,?,?,?,?,?,?)',
        [_s(side), a.item, a.type, a.skill.name, a.ctx.name, a.correct ? 1 : 0, a.ms, a.at.millisecondsSinceEpoch, a.pattern, a.lesson, a.mode]);
    notifyListeners();
  }

  List<Attempt> attempts(AppSide side, {String? item, int limit = 5000}) => [
        for (final r in _db.select('SELECT * FROM attempt WHERE side = ? ${item == null ? '' : 'AND item = ?'} ORDER BY at DESC, id DESC LIMIT ?', [_s(side), ?item, limit]))
          Attempt(
            item: r['item'] as String,
            type: r['type'] as String,
            skill: Skill.values.byName(r['skill'] as String),
            ctx: AnsCtx.values.byName(r['ctx'] as String),
            correct: (r['correct'] as int) == 1,
            ms: r['ms'] as int,
            at: DateTime.fromMillisecondsSinceEpoch(r['at'] as int),
            pattern: r['pattern'] as String?,
            lesson: r['lesson'] as String?,
            mode: r['mode'] as String,
          ),
      ];

  int timesSeen(AppSide side, String item) => _db.select('SELECT count(*) AS n FROM attempt WHERE side = ? AND item = ?', [_s(side), item]).first['n'] as int;

  // ── lessons
  void markLesson(AppSide side, String lesson, double score) {
    _db.execute('INSERT INTO lesson_done(side, lesson, best, at) VALUES(?,?,?,?) ON CONFLICT(side, lesson) DO UPDATE SET best = max(best, excluded.best), at = excluded.at',
        [_s(side), lesson, score, _now]);
    notifyListeners();
  }

  Map<String, double> lessonsDone(AppSide side) => {
        for (final r in _db.select('SELECT lesson, best FROM lesson_done WHERE side = ?', [_s(side)])) r['lesson'] as String: (r['best'] as num).toDouble(),
      };

  // ── lesson stages (learn → practice rounds → exam; course_progress.dart)
  /// Raises the saved stage of [lesson] to [stage] (never lowers it).
  void setStage(AppSide side, String lesson, int stage) {
    _db.execute('INSERT INTO lesson_stage(side, lesson, stage, at) VALUES(?,?,?,?) ON CONFLICT(side, lesson) DO UPDATE SET stage = max(stage, excluded.stage), at = excluded.at',
        [_s(side), lesson, stage, _now]);
    notifyListeners();
  }

  /// Every saved lesson stage of a side (lesson id → stage).
  Map<String, int> stages(AppSide side) => {for (final r in _db.select('SELECT lesson, stage FROM lesson_stage WHERE side = ?', [_s(side)])) r['lesson'] as String: r['stage'] as int};

  /// Study seconds on one day (habit goal).
  int secondsOn(AppSide side, DateTime day) {
    final r = _db.select('SELECT seconds FROM study_time WHERE side = ? AND day = ?', [_s(side), dayKey(day)]);
    return r.isEmpty ? 0 : r.first['seconds'] as int;
  }

  /// Days (day key → seconds) studied in the last [days] days.
  Map<String, int> secondsByDay(AppSide side, {int days = 60}) {
    final from = dayKey(clock().subtract(Duration(days: days - 1)));
    return {for (final r in _db.select('SELECT day, seconds FROM study_time WHERE side = ? AND day >= ?', [_s(side), from])) r['day'] as String: r['seconds'] as int};
  }

  int stage(AppSide side, String lesson) {
    final r = _db.select('SELECT stage FROM lesson_stage WHERE side = ? AND lesson = ?', [_s(side), lesson]);
    return r.isEmpty ? 0 : r.first['stage'] as int;
  }

  /// Level exams passed (best ratio ≥ pass mark), by level id.
  Set<String> levelsPassed(AppSide side, {double mark = 0.7}) => {
        for (final r in _db.select("SELECT ref, max(CAST(score AS REAL) / total) AS best FROM exam WHERE side = ? AND kind = 'level' AND total > 0 GROUP BY ref", [_s(side)]))
          if ((r['best'] as num).toDouble() >= mark) r['ref'] as String,
      };

  // ── exams
  void addExam(AppSide side, String kind, String ref, int score, int total) {
    _db.execute('INSERT INTO exam(side, kind, ref, score, total, at) VALUES(?,?,?,?,?,?)', [_s(side), kind, ref, score, total, _now]);
    notifyListeners();
  }

  List<ExamResult> exams(AppSide side) => [
        for (final r in _db.select('SELECT * FROM exam WHERE side = ? ORDER BY at DESC LIMIT 50', [_s(side)]))
          ExamResult(r['kind'] as String, r['ref'] as String, r['score'] as int, r['total'] as int, DateTime.fromMillisecondsSinceEpoch(r['at'] as int)),
      ];

  // ── placement
  void setPlacement(AppSide side, int level) {
    _db.execute('INSERT INTO placement(side, level, at) VALUES(?,?,?) ON CONFLICT(side) DO UPDATE SET level = excluded.level, at = excluded.at', [_s(side), level, _now]);
    notifyListeners();
  }

  int? placement(AppSide side) {
    final r = _db.select('SELECT level FROM placement WHERE side = ?', [_s(side)]);
    return r.isEmpty ? null : r.first['level'] as int;
  }

  // ── time
  void addTime(AppSide side, int seconds) {
    if (seconds <= 0) return;
    _db.execute('INSERT INTO study_time(side, day, seconds) VALUES(?,?,?) ON CONFLICT(side, day) DO UPDATE SET seconds = seconds + excluded.seconds',
        [_s(side), dayKey(clock()), seconds.clamp(0, 3 * 3600)]);
    notifyListeners();
  }

  int totalSeconds(AppSide side) => (_db.select('SELECT coalesce(sum(seconds), 0) AS n FROM study_time WHERE side = ?', [_s(side)]).first['n'] as num).toInt();

  // ── remedial plans (key = cause + target)
  void setRemedial(AppSide side, String key, int stage, String status) {
    _db.execute('INSERT INTO remedial(side, key, stage, status, at) VALUES(?,?,?,?,?) ON CONFLICT(side, key) DO UPDATE SET stage = excluded.stage, status = excluded.status, at = excluded.at',
        [_s(side), key, stage, status, _now]);
    notifyListeners();
  }

  ({int stage, String status})? remedial(AppSide side, String key) {
    final r = _db.select('SELECT stage, status FROM remedial WHERE side = ? AND key = ?', [_s(side), key]);
    return r.isEmpty ? null : (stage: r.first['stage'] as int, status: r.first['status'] as String);
  }

  // ── sentences from the translator
  int addMyLesson(AppSide side, String src, String translation) {
    _db.execute('INSERT INTO my_lesson(side, src, translation, at) VALUES(?,?,?,?)', [_s(side), src.trim(), translation.trim(), _now]);
    notifyListeners();
    return _db.lastInsertRowId;
  }

  void removeMyLesson(int id) {
    _db.execute('DELETE FROM my_lesson WHERE id = ?', [id]);
    notifyListeners();
  }

  List<({int id, String src, String translation})> myLessons(AppSide side) => [
        for (final r in _db.select('SELECT * FROM my_lesson WHERE side = ? ORDER BY at DESC', [_s(side)]))
          (id: r['id'] as int, src: r['src'] as String, translation: r['translation'] as String),
      ];
}
