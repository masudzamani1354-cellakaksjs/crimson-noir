// «مکالمه» history on the phone (2026-12-27, «unlimited conversation»): every session and every turn is kept in
// SQLite (the app's own database, tables created on first use), so a conversation has no turn or length cap, survives
// an app restart and is read back a page at a time (the screen never holds the whole history in memory).
// Also keeps a small cache of answered /v1/converse requests: an identical request is answered offline, at no quota.
import 'dart:convert';

import 'package:sqflite/sqflite.dart';

class ConvTurn {
  ConvTurn({required this.id, required this.sessionId, required this.mine, required this.data, required this.createdAt});
  final int id;
  final int sessionId;
  final bool mine; // true = the tourist (fa/en), false = the Japanese speaker
  Map<String, dynamic> data;
  final DateTime createdAt;

  String get ja => data['japanese'] as String? ?? '';
  String get fa => data['persian'] as String? ?? '';
  String get en => data['english'] as String? ?? '';
  String get transcript => data['transcript'] as String? ?? '';
  List<Map<String, dynamic>> get segments => ((data['segments'] as List?) ?? const []).cast<Map>().map((m) => m.cast<String, dynamic>()).toList();
  List<Map<String, dynamic>> get variants => ((data['variants'] as List?) ?? const []).cast<Map>().map((m) => m.cast<String, dynamic>()).toList();

  /// What this turn said, for the model's context (the speaker's own words; the Japanese if nothing else).
  String get contextText => transcript.isNotEmpty ? transcript : (mine ? fa : ja);

  factory ConvTurn.fromRow(Map<String, Object?> r) => ConvTurn(
    id: r['id'] as int,
    sessionId: r['session_id'] as int,
    mine: (r['mine'] as int? ?? 0) == 1,
    data: _decode(r['json'] as String?),
    createdAt: DateTime.fromMillisecondsSinceEpoch(r['created_at'] as int? ?? 0),
  );
}

Map<String, dynamic> _decode(String? s) {
  if (s == null || s.isEmpty) return <String, dynamic>{};
  try {
    final j = jsonDecode(s);
    return j is Map ? j.cast<String, dynamic>() : <String, dynamic>{};
  } catch (_) {
    return <String, dynamic>{};
  }
}

class ConvSession {
  ConvSession({required this.id, required this.title, required this.createdAt, required this.updatedAt, this.summary = '', this.summaryUpto = 0, this.turnCount = 0});
  final int id;
  final String title;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Rolling memory made by the model: everything up to turn id [summaryUpto] folded in.
  final String summary;
  final int summaryUpto;
  final int turnCount;
}

/// Storage of conversation sessions and turns. Turn ids grow with time inside a session.
abstract class ConversationStore {
  Future<ConvSession> createSession({String title = ''});
  Future<ConvSession?> session(int id);

  /// Newest first.
  Future<List<ConvSession>> sessions({int limit = 200});
  Future<void> deleteSession(int id);

  /// Removes every turn of a session (and its memory); the session itself stays.
  Future<void> clearSession(int id);
  Future<void> renameSession(int id, String title);

  Future<ConvTurn> addTurn(int sessionId, {required bool mine, required Map<String, dynamic> data});
  Future<void> updateTurn(ConvTurn t);

  /// Up to [limit] turns with id < [beforeId] (all when null), returned OLDEST FIRST.
  Future<List<ConvTurn>> turnsBefore(int sessionId, {int? beforeId, int limit = 60});

  /// Up to [limit] turns with id > [afterId], oldest first.
  Future<List<ConvTurn>> turnsAfter(int sessionId, {required int afterId, int limit = 60});

  /// Turns with afterId < id < beforeId, oldest first, at most [limit].
  Future<List<ConvTurn>> turnsBetween(int sessionId, {required int afterId, required int beforeId, int limit = 60});
  Future<int> countBetween(int sessionId, {required int afterId, required int beforeId});
  Future<int> count(int sessionId);
  Future<void> setSummary(int sessionId, String summary, int upto);

  Future<Map<String, dynamic>?> cacheGet(String key);
  Future<void> cachePut(String key, Map<String, dynamic> value);
}

/// Session title from its first message (a short, single-line excerpt).
String sessionTitleFrom(String text) {
  final t = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  return t.length <= 40 ? t : '${t.substring(0, 40)}…';
}

/// SQLite store over the app database (or any [Database]; tests use sqflite_common_ffi).
class SqliteConversationStore implements ConversationStore {
  SqliteConversationStore._(this.db);
  final Database db;
  static const cacheRows = 500;

  static Future<SqliteConversationStore> open(Database db) async {
    await db.execute('''CREATE TABLE IF NOT EXISTS conv_session(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      title TEXT NOT NULL DEFAULT '',
      created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL,
      summary TEXT NOT NULL DEFAULT '', summary_upto INTEGER NOT NULL DEFAULT 0)''');
    await db.execute('''CREATE TABLE IF NOT EXISTS conv_turn(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      session_id INTEGER NOT NULL,
      created_at INTEGER NOT NULL,
      mine INTEGER NOT NULL,
      json TEXT NOT NULL)''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_conv_turn_session ON conv_turn(session_id, id)');
    await db.execute('CREATE TABLE IF NOT EXISTS conv_cache(key TEXT PRIMARY KEY, json TEXT NOT NULL, created_at INTEGER NOT NULL)');
    return SqliteConversationStore._(db);
  }

  int get _now => DateTime.now().millisecondsSinceEpoch;

  ConvSession _session(Map<String, Object?> r) => ConvSession(
    id: r['id'] as int,
    title: r['title'] as String? ?? '',
    createdAt: DateTime.fromMillisecondsSinceEpoch(r['created_at'] as int? ?? 0),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(r['updated_at'] as int? ?? 0),
    summary: r['summary'] as String? ?? '',
    summaryUpto: r['summary_upto'] as int? ?? 0,
    turnCount: r['n'] as int? ?? 0,
  );

  @override
  Future<ConvSession> createSession({String title = ''}) async {
    final id = await db.insert('conv_session', {'title': title, 'created_at': _now, 'updated_at': _now});
    return (await session(id))!;
  }

  static const _sel = 'SELECT s.*, (SELECT COUNT(*) FROM conv_turn t WHERE t.session_id = s.id) AS n FROM conv_session s';

  @override
  Future<ConvSession?> session(int id) async {
    final r = await db.rawQuery('$_sel WHERE s.id = ?', [id]);
    return r.isEmpty ? null : _session(r.first);
  }

  @override
  Future<List<ConvSession>> sessions({int limit = 200}) async =>
      (await db.rawQuery('$_sel ORDER BY s.updated_at DESC, s.id DESC LIMIT ?', [limit])).map(_session).toList();

  @override
  Future<void> deleteSession(int id) async {
    await db.transaction((tx) async {
      await tx.delete('conv_turn', where: 'session_id = ?', whereArgs: [id]);
      await tx.delete('conv_session', where: 'id = ?', whereArgs: [id]);
    });
  }

  @override
  Future<void> clearSession(int id) async {
    await db.transaction((tx) async {
      await tx.delete('conv_turn', where: 'session_id = ?', whereArgs: [id]);
      await tx.update('conv_session', {'summary': '', 'summary_upto': 0, 'updated_at': _now}, where: 'id = ?', whereArgs: [id]);
    });
  }

  @override
  Future<void> renameSession(int id, String title) async {
    await db.update('conv_session', {'title': title}, where: 'id = ?', whereArgs: [id]);
  }

  @override
  Future<ConvTurn> addTurn(int sessionId, {required bool mine, required Map<String, dynamic> data}) async {
    final now = _now;
    final id = await db.insert('conv_turn', {'session_id': sessionId, 'created_at': now, 'mine': mine ? 1 : 0, 'json': jsonEncode(data)});
    await db.update('conv_session', {'updated_at': now}, where: 'id = ?', whereArgs: [sessionId]);
    return ConvTurn(id: id, sessionId: sessionId, mine: mine, data: data, createdAt: DateTime.fromMillisecondsSinceEpoch(now));
  }

  @override
  Future<void> updateTurn(ConvTurn t) async {
    await db.update('conv_turn', {'json': jsonEncode(t.data)}, where: 'id = ?', whereArgs: [t.id]);
  }

  @override
  Future<List<ConvTurn>> turnsBefore(int sessionId, {int? beforeId, int limit = 60}) async {
    final rows = await db.query(
      'conv_turn',
      where: beforeId == null ? 'session_id = ?' : 'session_id = ? AND id < ?',
      whereArgs: beforeId == null ? [sessionId] : [sessionId, beforeId],
      orderBy: 'id DESC',
      limit: limit,
    );
    return rows.reversed.map(ConvTurn.fromRow).toList();
  }

  @override
  Future<List<ConvTurn>> turnsAfter(int sessionId, {required int afterId, int limit = 60}) async =>
      (await db.query('conv_turn', where: 'session_id = ? AND id > ?', whereArgs: [sessionId, afterId], orderBy: 'id ASC', limit: limit)).map(ConvTurn.fromRow).toList();

  @override
  Future<List<ConvTurn>> turnsBetween(int sessionId, {required int afterId, required int beforeId, int limit = 60}) async => (await db.query(
    'conv_turn',
    where: 'session_id = ? AND id > ? AND id < ?',
    whereArgs: [sessionId, afterId, beforeId],
    orderBy: 'id ASC',
    limit: limit,
  )).map(ConvTurn.fromRow).toList();

  @override
  Future<int> countBetween(int sessionId, {required int afterId, required int beforeId}) async =>
      Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM conv_turn WHERE session_id = ? AND id > ? AND id < ?', [sessionId, afterId, beforeId])) ?? 0;

  @override
  Future<int> count(int sessionId) async => Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM conv_turn WHERE session_id = ?', [sessionId])) ?? 0;

  @override
  Future<void> setSummary(int sessionId, String summary, int upto) async {
    await db.update('conv_session', {'summary': summary, 'summary_upto': upto}, where: 'id = ?', whereArgs: [sessionId]);
  }

  @override
  Future<Map<String, dynamic>?> cacheGet(String key) async {
    final r = await db.query('conv_cache', columns: ['json'], where: 'key = ?', whereArgs: [key], limit: 1);
    if (r.isEmpty) return null;
    final m = _decode(r.first['json'] as String?);
    return m.isEmpty ? null : m;
  }

  int _puts = 0;
  @override
  Future<void> cachePut(String key, Map<String, dynamic> value) async {
    await db.insert('conv_cache', {'key': key, 'json': jsonEncode(value), 'created_at': _now}, conflictAlgorithm: ConflictAlgorithm.replace);
    // keep the newest [cacheRows] answers (checked every 25 writes)
    if (++_puts % 25 == 0) {
      await db.rawDelete('DELETE FROM conv_cache WHERE key NOT IN (SELECT key FROM conv_cache ORDER BY created_at DESC LIMIT ?)', [cacheRows]);
    }
  }
}

/// In-memory store (no database available: widget tests, a failed database open). Same behaviour, lost on exit.
class MemoryConversationStore implements ConversationStore {
  final _sessions = <int, ConvSession>{};
  final _turns = <int, List<ConvTurn>>{};
  final _cache = <String, Map<String, dynamic>>{};
  int _sid = 0, _tid = 0;

  ConvSession _with(ConvSession s, {String? title, String? summary, int? upto}) => ConvSession(
    id: s.id,
    title: title ?? s.title,
    createdAt: s.createdAt,
    updatedAt: DateTime.now(),
    summary: summary ?? s.summary,
    summaryUpto: upto ?? s.summaryUpto,
    turnCount: _turns[s.id]?.length ?? 0,
  );

  @override
  Future<ConvSession> createSession({String title = ''}) async {
    final s = ConvSession(id: ++_sid, title: title, createdAt: DateTime.now(), updatedAt: DateTime.now());
    _sessions[s.id] = s;
    _turns[s.id] = [];
    return s;
  }

  @override
  Future<ConvSession?> session(int id) async => _sessions[id] == null ? null : _with(_sessions[id]!);

  @override
  Future<List<ConvSession>> sessions({int limit = 200}) async =>
      (_sessions.values.map(_with).toList()..sort((a, b) => b.id.compareTo(a.id))).take(limit).toList();

  @override
  Future<void> deleteSession(int id) async {
    _sessions.remove(id);
    _turns.remove(id);
  }

  @override
  Future<void> clearSession(int id) async {
    _turns[id]?.clear();
    if (_sessions[id] != null) _sessions[id] = _with(_sessions[id]!, summary: '', upto: 0);
  }

  @override
  Future<void> renameSession(int id, String title) async {
    if (_sessions[id] != null) _sessions[id] = _with(_sessions[id]!, title: title);
  }

  @override
  Future<ConvTurn> addTurn(int sessionId, {required bool mine, required Map<String, dynamic> data}) async {
    final t = ConvTurn(id: ++_tid, sessionId: sessionId, mine: mine, data: data, createdAt: DateTime.now());
    (_turns[sessionId] ??= []).add(t);
    return t;
  }

  @override
  Future<void> updateTurn(ConvTurn t) async {}

  List<ConvTurn> _of(int s) => _turns[s] ?? const [];

  @override
  Future<List<ConvTurn>> turnsBefore(int sessionId, {int? beforeId, int limit = 60}) async {
    final all = _of(sessionId).where((t) => beforeId == null || t.id < beforeId).toList();
    return all.sublist(all.length > limit ? all.length - limit : 0);
  }

  @override
  Future<List<ConvTurn>> turnsAfter(int sessionId, {required int afterId, int limit = 60}) async => _of(sessionId).where((t) => t.id > afterId).take(limit).toList();

  @override
  Future<List<ConvTurn>> turnsBetween(int sessionId, {required int afterId, required int beforeId, int limit = 60}) async =>
      _of(sessionId).where((t) => t.id > afterId && t.id < beforeId).take(limit).toList();

  @override
  Future<int> countBetween(int sessionId, {required int afterId, required int beforeId}) async => _of(sessionId).where((t) => t.id > afterId && t.id < beforeId).length;

  @override
  Future<int> count(int sessionId) async => _of(sessionId).length;

  @override
  Future<void> setSummary(int sessionId, String summary, int upto) async {
    if (_sessions[sessionId] != null) _sessions[sessionId] = _with(_sessions[sessionId]!, summary: summary, upto: upto);
  }

  @override
  Future<Map<String, dynamic>?> cacheGet(String key) async => _cache[key];

  @override
  Future<void> cachePut(String key, Map<String, dynamic> value) async {
    _cache[key] = value;
    if (_cache.length > SqliteConversationStore.cacheRows) _cache.remove(_cache.keys.first);
  }
}
