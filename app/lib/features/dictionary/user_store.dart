// The user's own dictionary data, fully offline: saved words (favorites), personal collections,
// spaced-review state, cached AI Persian meanings and stroke-practice scores.
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

class Collection {
  Collection({required this.id, required this.name, required this.count, required this.createdAt});
  final int id;
  final String name;
  final int count;
  final DateTime createdAt;
}

class ReviewCard {
  ReviewCard({required this.entryId, required this.box, required this.due, required this.correct, required this.wrong});
  final int entryId;
  final int box; // 1..5 (Leitner)
  final DateTime due;
  final int correct;
  final int wrong;
}

class UserStore extends ChangeNotifier {
  UserStore._(this._db) {
    _migrate();
  }

  static UserStore? _instance;
  static Future<UserStore>? _opening;

  static Future<UserStore> open() async {
    final i = _instance;
    if (i != null) return i;
    return _opening ??=
        () async {
          final dir = await getApplicationSupportDirectory();
          final s = UserStore._(sqlite3.open('${dir.path}/user_words.sqlite'));
          _instance = s;
          return s;
        }().catchError((Object e) {
          _opening = null; // allow a retry
          throw e;
        });
  }

  /// Tests: make every screen use [store].
  @visibleForTesting
  static void debugUse(UserStore store) => _instance = store;

  /// In-memory store for tests.
  @visibleForTesting
  static UserStore inMemory() => UserStore._(sqlite3.openInMemory());

  final Database _db;

  /// Leitner intervals per box (box 1 = again today).
  static const intervals = [Duration.zero, Duration(hours: 8), Duration(days: 1), Duration(days: 3), Duration(days: 7), Duration(days: 16)];

  void _migrate() {
    final v = _db.select('PRAGMA user_version').first.values.first as int;
    if (v < 1) {
      _db.execute('''
CREATE TABLE IF NOT EXISTS favorite(entry_id INTEGER PRIMARY KEY, added_at INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS collection(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, created_at INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS collection_item(collection_id INTEGER NOT NULL, entry_id INTEGER NOT NULL, added_at INTEGER NOT NULL,
  PRIMARY KEY(collection_id, entry_id));
CREATE TABLE IF NOT EXISTS review(entry_id INTEGER PRIMARY KEY, box INTEGER NOT NULL, due INTEGER NOT NULL,
  correct INTEGER NOT NULL DEFAULT 0, wrong INTEGER NOT NULL DEFAULT 0);
CREATE TABLE IF NOT EXISTS fa_cache(entry_id INTEGER PRIMARY KEY, json TEXT NOT NULL, fetched_at INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS practice(ch TEXT NOT NULL, at INTEGER NOT NULL, score INTEGER NOT NULL);
CREATE INDEX IF NOT EXISTS practice_ch ON practice(ch);
PRAGMA user_version = 1;
''');
    }
  }

  int get _now => DateTime.now().millisecondsSinceEpoch;

  // ---- favorites (saved words) ----
  // Saved ids and Persian glosses are asked for by every result tile while a list scrolls: answered from memory
  // (kept in step with every write below) instead of one SQLite query + JSON decode per tile build.
  Set<int>? _favIds;
  final Map<int, String?> _glossMemo = {};

  bool isFavorite(int entryId) =>
      (_favIds ??= {for (final r in _db.select('SELECT entry_id FROM favorite')) r['entry_id'] as int}).contains(entryId);

  void setFavorite(int entryId, bool on) {
    if (on) {
      _db.execute('INSERT OR IGNORE INTO favorite VALUES(?, ?)', [entryId, _now]);
      _favIds?.add(entryId);
      _db.execute('INSERT OR IGNORE INTO review(entry_id, box, due) VALUES(?, 1, ?)', [entryId, _now]);
    } else {
      _db.execute('DELETE FROM favorite WHERE entry_id = ?', [entryId]);
      _favIds?.remove(entryId);
      if (!_inAnyCollection(entryId)) _db.execute('DELETE FROM review WHERE entry_id = ?', [entryId]);
    }
    notifyListeners();
  }

  List<int> favorites() => [for (final r in _db.select('SELECT entry_id FROM favorite ORDER BY added_at DESC')) r['entry_id'] as int];

  // ---- collections ----
  List<Collection> collections() => [
    for (final r in _db.select(
      'SELECT c.id, c.name, c.created_at, (SELECT count(*) FROM collection_item i WHERE i.collection_id = c.id) AS n '
      'FROM collection c ORDER BY c.created_at DESC',
    ))
      Collection(
        id: r['id'] as int,
        name: r['name'] as String,
        count: r['n'] as int,
        createdAt: DateTime.fromMillisecondsSinceEpoch(r['created_at'] as int),
      ),
  ];

  int createCollection(String name) {
    _db.execute('INSERT INTO collection(name, created_at) VALUES(?, ?)', [name.trim(), _now]);
    final id = _db.lastInsertRowId;
    notifyListeners();
    return id;
  }

  void renameCollection(int id, String name) {
    _db.execute('UPDATE collection SET name = ? WHERE id = ?', [name.trim(), id]);
    notifyListeners();
  }

  void deleteCollection(int id) {
    final ids = collectionItems(id);
    _db.execute('DELETE FROM collection_item WHERE collection_id = ?', [id]);
    _db.execute('DELETE FROM collection WHERE id = ?', [id]);
    for (final e in ids) {
      if (!isFavorite(e) && !_inAnyCollection(e)) _db.execute('DELETE FROM review WHERE entry_id = ?', [e]);
    }
    notifyListeners();
  }

  List<int> collectionItems(int collectionId) => [
    for (final r in _db.select('SELECT entry_id FROM collection_item WHERE collection_id = ? ORDER BY added_at DESC', [collectionId]))
      r['entry_id'] as int,
  ];

  Set<int> collectionsOf(int entryId) => {
    for (final r in _db.select('SELECT collection_id FROM collection_item WHERE entry_id = ?', [entryId])) r['collection_id'] as int,
  };

  bool _inAnyCollection(int entryId) => _db.select('SELECT 1 FROM collection_item WHERE entry_id = ? LIMIT 1', [entryId]).isNotEmpty;

  void setInCollection(int collectionId, int entryId, bool on) {
    if (on) {
      _db.execute('INSERT OR IGNORE INTO collection_item VALUES(?, ?, ?)', [collectionId, entryId, _now]);
      _db.execute('INSERT OR IGNORE INTO review(entry_id, box, due) VALUES(?, 1, ?)', [entryId, _now]);
    } else {
      _db.execute('DELETE FROM collection_item WHERE collection_id = ? AND entry_id = ?', [collectionId, entryId]);
      if (!isFavorite(entryId) && !_inAnyCollection(entryId)) _db.execute('DELETE FROM review WHERE entry_id = ?', [entryId]);
    }
    notifyListeners();
  }

  // ---- review (Leitner) ----
  /// Cards due now, optionally limited to one collection (null = all saved words).
  List<ReviewCard> dueCards({int? collectionId, int limit = 50, bool includeNotDue = false}) {
    final filter = collectionId == null
        ? ''
        : 'AND r.entry_id IN (SELECT entry_id FROM collection_item WHERE collection_id = $collectionId)';
    final due = includeNotDue ? '' : 'AND r.due <= $_now';
    return [
      for (final r in _db.select('SELECT * FROM review r WHERE 1=1 $due $filter ORDER BY r.due, r.box LIMIT ?', [limit]))
        ReviewCard(
          entryId: r['entry_id'] as int,
          box: r['box'] as int,
          due: DateTime.fromMillisecondsSinceEpoch(r['due'] as int),
          correct: r['correct'] as int,
          wrong: r['wrong'] as int,
        ),
    ];
  }

  int dueCount({int? collectionId}) => dueCards(collectionId: collectionId, limit: 100000).length;

  ({int total, int mastered, int learning}) reviewStats() {
    final r = _db.select('SELECT count(*) AS t, sum(box >= 4) AS m, sum(box < 4) AS l FROM review').first;
    return (total: r['t'] as int, mastered: (r['m'] as int?) ?? 0, learning: (r['l'] as int?) ?? 0);
  }

  void answer(int entryId, bool knew) {
    final rows = _db.select('SELECT box FROM review WHERE entry_id = ?', [entryId]);
    final box = rows.isEmpty ? 1 : rows.first['box'] as int;
    final nb = knew ? min(box + 1, 5) : 1;
    final due = DateTime.now().add(intervals[nb]).millisecondsSinceEpoch;
    _db.execute(
      'INSERT INTO review(entry_id, box, due, correct, wrong) VALUES(?, ?, ?, ?, ?) '
      'ON CONFLICT(entry_id) DO UPDATE SET box = excluded.box, due = excluded.due, '
      'correct = correct + excluded.correct, wrong = wrong + excluded.wrong',
      [entryId, nb, due, knew ? 1 : 0, knew ? 0 : 1],
    );
    notifyListeners();
  }

  // ---- AI Persian meanings cache ----
  Map<String, dynamic>? cachedPersian(int entryId) {
    final r = _db.select('SELECT json FROM fa_cache WHERE entry_id = ?', [entryId]);
    return r.isEmpty ? null : (jsonDecode(r.first['json'] as String) as Map).cast<String, dynamic>();
  }

  void cachePersian(int entryId, Map<String, dynamic> json) {
    _db.execute('INSERT OR REPLACE INTO fa_cache VALUES(?, ?, ?)', [entryId, jsonEncode(json), _now]);
    _glossMemo.remove(entryId);
    notifyListeners();
  }

  /// Offline Persian search: entries whose cached AI Persian meanings contain [q], newest first.
  List<int> searchPersianCache(String q, {int limit = 60}) {
    final v = normalizePersian(q).trim();
    if (v.isEmpty) return const [];
    final rows = _db.select(
      'SELECT entry_id FROM fa_cache WHERE ${faSqlNorm('json')} LIKE ? OR ${faSqlJoined('json')} LIKE ? '
      'ORDER BY fetched_at DESC LIMIT ?',
      ['%$v%', '%${persianJoined(v)}%', limit],
    );
    return [for (final r in rows) r['entry_id'] as int];
  }

  /// Short Persian gloss for lists (first meaning of the first sense), if cached.
  String? persianGloss(int entryId) {
    if (_glossMemo.containsKey(entryId)) return _glossMemo[entryId];
    if (_glossMemo.length > 2000) _glossMemo.clear();
    return _glossMemo[entryId] = _persianGloss(entryId);
  }

  String? _persianGloss(int entryId) {
    final j = cachedPersian(entryId);
    final senses = j?['senses'];
    if (senses is List && senses.isNotEmpty) {
      final m = (senses.first as Map)['meanings_fa'];
      if (m is List && m.isNotEmpty) return m.take(2).join('، ');
    }
    return null;
  }

  // ---- stroke practice ----
  void logPractice(String ch, int score) {
    _db.execute('INSERT INTO practice VALUES(?, ?, ?)', [ch, _now, score]);
    notifyListeners();
  }

  int? bestScore(String ch) {
    final r = _db.select('SELECT max(score) AS s FROM practice WHERE ch = ?', [ch]);
    return r.first['s'] as int?;
  }

  Map<String, int> bestScores() => {
    for (final r in _db.select('SELECT ch, max(score) AS s FROM practice GROUP BY ch')) r['ch'] as String: r['s'] as int,
  };
}

/// Arabic yeh / alef maksura / kaf → Persian, no diacritics or tatweel, and no zero-width non-joiner, so typed and
/// stored Persian compare equal («بی‌نظمی», «بی نظمی», «بي‌نظمي» and «بیـنظمی» are one query).
String normalizePersian(String s) => s
    .replaceAll(RegExp('[\u064A\u0649]'), '\u06CC')
    .replaceAll('\u0643', '\u06A9')
    .replaceAll(RegExp('[\u064B-\u065F\u0670\u0640]'), '')
    .replaceAll(RegExp('[\u200c\u200d\u200f\u200e]'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ');

/// The same query with every separator removed («بینظمی»), for a second, looser match.
String persianJoined(String s) => normalizePersian(s).replaceAll(' ', '');

/// SQL for a stored Persian column compared like [normalizePersian]: ZWNJ/ZWJ → space, Arabic yeh/alef maksura/kaf
/// → Persian, and tatweel plus the common harakat (fathatan…sukun, superscript alef) removed, so a stored «مُعَلّم» or
/// «بیـنظمی» is found by «معلم» / «بی نظمی».
String faSqlNorm(String col) {
  var e = col;
  for (final c in const [8204, 8205]) {
    e = "replace($e, char($c), ' ')";
  }
  for (final (from, to) in const [(1610, 1740), (1609, 1740), (1603, 1705)]) {
    e = 'replace($e, char($from), char($to))';
  }
  for (final c in const [1600, 1611, 1612, 1613, 1614, 1615, 1616, 1617, 1618, 1648]) {
    e = "replace($e, char($c), '')";
  }
  return e;
}

/// SQL for a stored Persian column with every space and ZWNJ removed (compare with [persianJoined]).
String faSqlJoined(String col) => "replace(${faSqlNorm(col)}, ' ', '')";
