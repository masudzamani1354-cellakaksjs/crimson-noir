// Smart vocabulary memory: flashcards with real spaced repetition (SM-2, SuperMemo 2 as published by P. Woźniak,
// with Anki-style 10-minute relearning after a lapse), fully offline, for BOTH directions (Japanese words for
// Persian speakers, Persian words for Japanese speakers).
//   Sm2          — the scheduler (pure, unit-tested).
//   SrsStore     — the cards (SQLite, its own file), the daily review count, and the auto-add switch.
//   SrsPrefs     — auto-add words the user looks up (on by default; each word can be removed with one tap),
//                  daily goal, reminders.
// A word becomes a card when the user taps/looks it up in the split translation, sentence DNA, tone lab or the word
// table (and auto-add is on), or when they press its bookmark.
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart';
import '../../core/mode/app_side.dart';
import '../../core/notify/section_notify.dart';

/// Answer grades (the four buttons). Values are SM-2 quality scores.
enum SrsGrade { again, hard, good, easy }

extension SrsGradeX on SrsGrade {
  int get q => switch (this) { SrsGrade.again => 1, SrsGrade.hard => 3, SrsGrade.good => 4, SrsGrade.easy => 5 };
}

class Sm2State {
  const Sm2State({this.ease = 2.5, this.intervalDays = 0, this.reps = 0, this.lapses = 0});
  final double ease;
  final double intervalDays;
  final int reps;
  final int lapses;
}

class Sm2Result {
  Sm2Result(this.state, this.due);
  final Sm2State state;
  final DateTime due;
}

class Sm2 {
  Sm2._();
  static const minEase = 1.3;
  static const relearn = Duration(minutes: 10);

  /// SM-2: q < 3 → the card starts over (reps 0, due again in 10 minutes, a lapse counted); otherwise the interval
  /// goes 1 day → 6 days → previous × ease. Ease: EF' = EF + (0.1 − (5−q)(0.08 + (5−q)·0.02)), floor 1.3.
  /// "easy" additionally multiplies the interval by 1.3 (Anki's easy bonus); "hard" never grows faster than ×1.2.
  static Sm2Result schedule(Sm2State s, SrsGrade g, DateTime now) {
    final q = g.q;
    final ease = math.max(minEase, s.ease + (0.1 - (5 - q) * (0.08 + (5 - q) * 0.02)));
    if (q < 3) {
      return Sm2Result(Sm2State(ease: ease, intervalDays: 0, reps: 0, lapses: s.lapses + 1), now.add(relearn));
    }
    double ivl;
    if (s.reps == 0) {
      ivl = g == SrsGrade.easy ? 4 : 1;
    } else if (s.reps == 1) {
      ivl = g == SrsGrade.hard ? 3 : 6;
    } else {
      ivl = g == SrsGrade.hard ? s.intervalDays * 1.2 : s.intervalDays * ease;
      if (g == SrsGrade.easy) ivl *= 1.3;
    }
    ivl = math.max(1, ivl);
    return Sm2Result(
      Sm2State(ease: ease, intervalDays: ivl, reps: s.reps + 1, lapses: s.lapses),
      now.add(Duration(minutes: (ivl * 24 * 60).round())),
    );
  }

  /// Short label of the next interval for a button («۱۰ دقیقه», «۶ روز» / 「10分」「6日」).
  static String preview(Sm2State s, SrsGrade g, {bool ja = false}) {
    final now = DateTime(2000);
    final d = schedule(s, g, now).due.difference(now);
    if (d.inMinutes < 60) return ja ? '${d.inMinutes}分' : tr('${_fa(d.inMinutes)} دقیقه', '${d.inMinutes} 分');
    if (d.inHours < 24) return ja ? '${d.inHours}時間' : tr('${_fa(d.inHours)} ساعت', '${d.inHours} 時間');
    final days = (d.inMinutes / 1440).round();
    if (days < 60) return ja ? '$days日' : tr('${_fa(days)} روز', '${days} 日');
    final months = (days / 30).round();
    return ja ? '$monthsか月' : tr('${_fa(months)} ماه', '${months} か月');
  }

  static String _fa(int n) => n.toString().replaceAllMapped(RegExp(r'\d'), (m) => '۰۱۲۳۴۵۶۷۸۹'[int.parse(m[0]!)]);
}

class SrsCard {
  SrsCard({
    required this.id,
    required this.lang,
    required this.front,
    this.reading,
    this.latin,
    required this.meaning,
    this.context,
    required this.source,
    required this.state,
    required this.due,
    required this.created,
  });
  final int id;

  /// Language of the word: 'ja' (for Persian speakers) or 'fa' (for Japanese speakers).
  final String lang;
  final String front;

  /// Hiragana reading (Japanese, from the device engine) — null when the engine had none.
  final String? reading;

  /// Romaji (Japanese) or checked Finglish (Persian).
  final String? latin;

  /// Meaning in the learner's language.
  final String meaning;

  /// The sentence it was met in.
  final String? context;
  final String source;
  final Sm2State state;
  final DateTime due;
  final DateTime created;
}

class SrsPrefs {
  SrsPrefs._();
  static final ValueNotifier<bool> autoAdd = ValueNotifier(true);
  static final ValueNotifier<int> dailyGoal = ValueNotifier(20);
  static final ValueNotifier<bool> reminders = ValueNotifier(true);

  static Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      autoAdd.value = p.getBool('srs.auto') ?? true;
      dailyGoal.value = p.getInt('srs.goal') ?? 20;
      reminders.value = p.getBool('srs.remind') ?? true;
    } catch (_) {}
  }

  static Future<void> set({bool? auto, int? goal, bool? remind}) async {
    if (auto != null) autoAdd.value = auto;
    if (goal != null) dailyGoal.value = goal.clamp(5, 200);
    if (remind != null) reminders.value = remind;
    try {
      final p = await SharedPreferences.getInstance();
      if (auto != null) await p.setBool('srs.auto', auto);
      if (goal != null) await p.setInt('srs.goal', dailyGoal.value);
      if (remind != null) await p.setBool('srs.remind', remind);
    } catch (_) {}
  }
}

class SrsStore extends ChangeNotifier {
  SrsStore._(this._db) {
    _db.execute('''
CREATE TABLE IF NOT EXISTS card(
  id INTEGER PRIMARY KEY AUTOINCREMENT, lang TEXT NOT NULL, front TEXT NOT NULL, reading TEXT, latin TEXT,
  meaning TEXT NOT NULL, context TEXT, source TEXT NOT NULL,
  ease REAL NOT NULL DEFAULT 2.5, ivl REAL NOT NULL DEFAULT 0, reps INTEGER NOT NULL DEFAULT 0, lapses INTEGER NOT NULL DEFAULT 0,
  due INTEGER NOT NULL, created INTEGER NOT NULL, reviewed INTEGER,
  UNIQUE(lang, front));
CREATE INDEX IF NOT EXISTS card_due ON card(due);
CREATE TABLE IF NOT EXISTS daily(day TEXT PRIMARY KEY, n INTEGER NOT NULL DEFAULT 0);
''');
  }
  final Database _db;

  static SrsStore? _i;
  static Future<SrsStore>? _opening;
  static SrsStore? get instanceOrNull => _i;

  static Future<SrsStore> open() async {
    final i = _i;
    if (i != null) return i;
    return _opening ??= () async {
      final dir = await getApplicationSupportDirectory();
      return _i = SrsStore._(sqlite3.open('${dir.path}/srs.sqlite'));
    }()
        .catchError((Object e) {
      _opening = null;
      throw e;
    });
  }

  @visibleForTesting
  static SrsStore inMemory() => _i = SrsStore._(sqlite3.openInMemory());
  @visibleForTesting
  static void debugReset() {
    _i = null;
    _opening = null;
  }

  /// Tests: the clock.
  DateTime Function() clock = DateTime.now;
  int get _now => clock().millisecondsSinceEpoch;

  static String dayKey(DateTime t) => '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';

  SrsCard _card(Row r) => SrsCard(
        id: r['id'] as int,
        lang: r['lang'] as String,
        front: r['front'] as String,
        reading: r['reading'] as String?,
        latin: r['latin'] as String?,
        meaning: r['meaning'] as String,
        context: r['context'] as String?,
        source: r['source'] as String,
        state: Sm2State(ease: (r['ease'] as num).toDouble(), intervalDays: (r['ivl'] as num).toDouble(), reps: r['reps'] as int, lapses: r['lapses'] as int),
        due: DateTime.fromMillisecondsSinceEpoch(r['due'] as int),
        created: DateTime.fromMillisecondsSinceEpoch(r['created'] as int),
      );

  bool has(String lang, String front) => _db.select('SELECT 1 FROM card WHERE lang = ? AND front = ?', [lang, front.trim()]).isNotEmpty;

  /// Adds a new card (due now). An existing card for the same word keeps its schedule; its missing reading /
  /// Latin / meaning are filled in. Returns the card id.
  int add({required String lang, required String front, String? reading, String? latin, required String meaning, String? context, required String source}) {
    final f = front.trim();
    if (f.isEmpty) return -1;
    _db.execute(
      'INSERT INTO card(lang, front, reading, latin, meaning, context, source, due, created) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?) '
      'ON CONFLICT(lang, front) DO UPDATE SET reading = coalesce(card.reading, excluded.reading), latin = coalesce(card.latin, excluded.latin), '
      "meaning = CASE WHEN card.meaning = '' THEN excluded.meaning ELSE card.meaning END, context = coalesce(card.context, excluded.context)",
      [lang, f, reading, latin, meaning.trim(), context, source, _now, _now],
    );
    notifyListeners();
    return _db.select('SELECT id FROM card WHERE lang = ? AND front = ?', [lang, f]).first['id'] as int;
  }

  void remove(String lang, String front) {
    _db.execute('DELETE FROM card WHERE lang = ? AND front = ?', [lang, front.trim()]);
    notifyListeners();
  }

  void removeId(int id) {
    _db.execute('DELETE FROM card WHERE id = ?', [id]);
    notifyListeners();
  }

  /// Cards due now (oldest due first), optionally only one language.
  List<SrsCard> due({String? lang, int limit = 50, bool all = false}) => [
        for (final r in _db.select(
          'SELECT * FROM card WHERE 1=1 ${all ? '' : 'AND due <= ?'} ${lang == null ? '' : 'AND lang = ?'} ORDER BY due LIMIT ?',
          [if (!all) _now, ?lang, limit],
        ))
          _card(r),
      ];

  int dueCount({String? lang}) =>
      _db.select('SELECT count(*) AS n FROM card WHERE due <= ? ${lang == null ? '' : 'AND lang = ?'}', [_now, ?lang]).first['n'] as int;

  List<SrsCard> all({String? lang}) => [
        for (final r in _db.select('SELECT * FROM card ${lang == null ? '' : 'WHERE lang = ?'} ORDER BY created DESC', [?lang])) _card(r),
      ];

  int get total => _db.select('SELECT count(*) AS n FROM card').first['n'] as int;

  /// Cards whose interval reached 21 days ("mature" in Anki terms).
  int get mature => _db.select('SELECT count(*) AS n FROM card WHERE ivl >= 21').first['n'] as int;

  /// When the next card falls due (null without cards).
  DateTime? nextDue() {
    final r = _db.select('SELECT min(due) AS d FROM card').first['d'];
    return r == null ? null : DateTime.fromMillisecondsSinceEpoch(r as int);
  }

  int dueBy(DateTime t) => _db.select('SELECT count(*) AS n FROM card WHERE due <= ?', [t.millisecondsSinceEpoch]).first['n'] as int;

  SrsCard? byId(int id) {
    final r = _db.select('SELECT * FROM card WHERE id = ?', [id]);
    return r.isEmpty ? null : _card(r.first);
  }

  /// Applies an answer with SM-2 and counts it in today's reviews.
  SrsCard answer(int id, SrsGrade g) {
    final c = byId(id)!;
    final res = Sm2.schedule(c.state, g, clock());
    _db.execute('UPDATE card SET ease = ?, ivl = ?, reps = ?, lapses = ?, due = ?, reviewed = ? WHERE id = ?',
        [res.state.ease, res.state.intervalDays, res.state.reps, res.state.lapses, res.due.millisecondsSinceEpoch, _now, id]);
    _db.execute('INSERT INTO daily(day, n) VALUES(?, 1) ON CONFLICT(day) DO UPDATE SET n = n + 1', [dayKey(clock())]);
    notifyListeners();
    SectionNotify.I.markStudied(AppSideController.I.value).ignore(); // studied today (streak reminder stays quiet)
    return byId(id)!;
  }

  int reviewedToday() {
    final r = _db.select('SELECT n FROM daily WHERE day = ?', [dayKey(clock())]);
    return r.isEmpty ? 0 : r.first['n'] as int;
  }

  /// Consecutive days (ending today or yesterday) with at least one review.
  int streak() {
    var d = clock();
    var n = 0;
    if (_db.select('SELECT 1 FROM daily WHERE day = ?', [dayKey(d)]).isEmpty) d = d.subtract(const Duration(days: 1));
    while (_db.select('SELECT 1 FROM daily WHERE day = ? AND n > 0', [dayKey(d)]).isNotEmpty) {
      n++;
      d = d.subtract(const Duration(days: 1));
    }
    return n;
  }
}

/// Adds a looked-up word when auto-add is on (no-op otherwise, or when the store cannot open). Never throws.
Future<void> srsAutoAdd({required String lang, required String front, String? reading, String? latin, required String meaning, String? context, required String source}) async {
  if (!SrsPrefs.autoAdd.value || front.trim().isEmpty || meaning.trim().isEmpty) return;
  try {
    (await SrsStore.open()).add(lang: lang, front: front, reading: reading, latin: latin, meaning: meaning, context: context, source: source);
  } catch (_) {}
}
