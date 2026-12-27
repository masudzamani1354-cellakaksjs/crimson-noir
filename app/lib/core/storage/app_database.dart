import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../platform/desktop.dart';

import '../mode/app_side.dart';
import '../models/models.dart';

/// One saved translation (history row). Favorites are history rows with favorite = true.
class HistoryEntry {
  HistoryEntry({
    required this.id,
    required this.createdAt,
    required this.direction,
    required this.mode,
    required this.sourceText,
    required this.translation,
    required this.japaneseText,
    required this.resultJson,
    this.favorite = false,
  });
  final int id;
  final DateTime createdAt;
  final String direction;
  final String mode;
  final String sourceText;
  final String translation;
  final String japaneseText;
  final String resultJson;
  final bool favorite;

  TranslationResult get result => TranslationResult.decode(resultJson);

  factory HistoryEntry.fromRow(Map<String, Object?> r) => HistoryEntry(
    id: r['id'] as int,
    createdAt: DateTime.fromMillisecondsSinceEpoch(r['created_at'] as int),
    direction: r['direction'] as String? ?? 'auto',
    mode: r['mode'] as String? ?? 'standard',
    sourceText: r['source_text'] as String? ?? '',
    translation: r['translation'] as String? ?? '',
    japaneseText: r['japanese_text'] as String? ?? '',
    resultJson: r['result_json'] as String? ?? '{}',
    favorite: (r['favorite'] as int? ?? 0) == 1,
  );
}

enum PendingStatus { pending, sending, failed }

class PendingItem {
  PendingItem({
    required this.id,
    required this.createdAt,
    required this.request,
    required this.status,
    this.attempts = 0,
    this.lastErrorKind,
  });
  final int id;
  final DateTime createdAt;
  final TranslateRequest request;
  final PendingStatus status;
  final int attempts;
  final String? lastErrorKind;

  factory PendingItem.fromRow(Map<String, Object?> r) => PendingItem(
    id: r['id'] as int,
    createdAt: DateTime.fromMillisecondsSinceEpoch(r['created_at'] as int),
    request: TranslateRequest.fromJson((jsonDecode(r['request_json'] as String) as Map).cast<String, dynamic>()),
    status: PendingStatus.values.byName(r['status'] as String? ?? 'pending'),
    attempts: r['attempts'] as int? ?? 0,
    lastErrorKind: r['last_error_kind'] as String?,
  );
}

/// Local SQLite store: history, favorites, offline queue, analysis cache, local error log.
class AppDatabase {
  AppDatabase._(this.db);
  final Database db;

  /// Bumped whenever history / favorites / queue change, so screens can refresh.
  final ValueNotifier<int> revision = ValueNotifier(0);

  static const _version = 1;

  static Future<AppDatabase> open({DatabaseFactory? factory, String? path}) async {
    final f = factory ?? databaseFactory;
    final dbPath = path ?? p.join(await DesktopPlatform.databasesDir() ?? await f.getDatabasesPath(), 'crimson_noir.db');
    final db = await f.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(version: _version, onCreate: (db, v) => _create(db)),
    );
    return AppDatabase._(db);
  }

  static Future<void> _create(Database db) async {
    await db.execute('''CREATE TABLE history(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      created_at INTEGER NOT NULL,
      direction TEXT, mode TEXT,
      source_text TEXT, translation TEXT, japanese_text TEXT,
      result_json TEXT,
      favorite INTEGER NOT NULL DEFAULT 0)''');
    await db.execute('CREATE INDEX idx_history_created ON history(created_at DESC)');
    await db.execute('''CREATE TABLE pending_queue(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      created_at INTEGER NOT NULL,
      request_json TEXT NOT NULL,
      status TEXT NOT NULL DEFAULT 'pending',
      attempts INTEGER NOT NULL DEFAULT 0,
      last_error_kind TEXT)''');
    await db.execute('''CREATE TABLE analysis_cache(
      key TEXT PRIMARY KEY,
      sentence TEXT, json TEXT NOT NULL, created_at INTEGER NOT NULL)''');
    await db.execute('''CREATE TABLE error_log(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      time INTEGER NOT NULL, kind TEXT NOT NULL, http_status INTEGER,
      message TEXT, endpoint TEXT)''');
  }

  void _bump() => revision.value++;

  Future<void> close() => db.close();

  // ---------------- history / favorites ----------------
  Future<int> addHistory(TranslationResult r, {String mode = 'standard'}) async {
    final id = await db.insert('history', {
      'created_at': DateTime.now().millisecondsSinceEpoch,
      'direction': r.direction,
      'mode': mode,
      'source_text': r.sourceText,
      'translation': r.isFaToJa ? r.japanese : (r.translationNatural ?? ''),
      'japanese_text': r.japanese,
      'result_json': r.encode(),
      'favorite': 0,
    });
    _bump();
    return id;
  }

  Future<List<HistoryEntry>> history({String? query, bool favoritesOnly = false, int limit = 300}) async {
    final where = <String>[];
    final args = <Object?>[];
    if (favoritesOnly) where.add('favorite = 1');
    if (query != null && query.trim().isNotEmpty) {
      where.add('(source_text LIKE ? OR translation LIKE ? OR japanese_text LIKE ?)');
      final q = '%${query.trim()}%';
      args.addAll([q, q, q]);
    }
    final rows = await db.query(
      'history',
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: args,
      orderBy: 'created_at DESC',
      limit: limit,
    );
    return rows.map(HistoryEntry.fromRow).toList();
  }

  Future<HistoryEntry?> historyById(int id) async {
    final rows = await db.query('history', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : HistoryEntry.fromRow(rows.first);
  }

  Future<void> setFavorite(int id, bool fav) async {
    await db.update('history', {'favorite': fav ? 1 : 0}, where: 'id = ?', whereArgs: [id]);
    _bump();
  }

  Future<void> deleteHistory(int id) async {
    await db.delete('history', where: 'id = ?', whereArgs: [id]);
    _bump();
  }

  /// Clears history but keeps favorites.
  Future<int> clearHistory() async {
    final n = await db.delete('history', where: 'favorite = 0');
    _bump();
    return n;
  }

  Future<int> historyCount({bool favoritesOnly = false}) async {
    final r = await db.rawQuery('SELECT COUNT(*) c FROM history${favoritesOnly ? ' WHERE favorite = 1' : ''}');
    return (r.first['c'] as int?) ?? 0;
  }

  // ---------------- offline queue ----------------
  Future<int> enqueue(TranslateRequest req) async {
    final id = await db.insert('pending_queue', {
      'created_at': DateTime.now().millisecondsSinceEpoch,
      'request_json': jsonEncode(req.toJson()),
      'status': PendingStatus.pending.name,
    });
    _bump();
    return id;
  }

  Future<List<PendingItem>> pending() async {
    final rows = await db.query('pending_queue', orderBy: 'created_at ASC, id ASC');
    return rows.map(PendingItem.fromRow).toList();
  }

  Future<void> markPending(int id, PendingStatus status, {String? errorKind, bool incrementAttempts = false}) async {
    await db.rawUpdate(
      'UPDATE pending_queue SET status = ?, last_error_kind = COALESCE(?, last_error_kind), attempts = attempts + ? WHERE id = ?',
      [status.name, errorKind, incrementAttempts ? 1 : 0, id],
    );
    _bump();
  }

  Future<void> removePending(int id) async {
    await db.delete('pending_queue', where: 'id = ?', whereArgs: [id]);
    _bump();
  }

  /// Items left in "sending" by an app kill go back to pending.
  Future<void> resetStuckPending() async {
    await db.update(
      'pending_queue',
      {'status': PendingStatus.pending.name},
      where: 'status = ?',
      whereArgs: [PendingStatus.sending.name],
    );
  }

  // ---------------- analysis cache ----------------
  /// The Japanese side's analyses are explained in Japanese, so they are cached apart (Persian-side keys unchanged).
  static String analysisKey(String sentence, String? context) =>
      sha256.convert(utf8.encode('${isJaSide ? 'ja\u0000' : ''}$sentence\u0000${context ?? ''}')).toString();

  Future<AnalysisResult?> cachedAnalysis(String sentence, {String? context}) async {
    final rows = await db.query('analysis_cache', where: 'key = ?', whereArgs: [analysisKey(sentence, context)], limit: 1);
    if (rows.isEmpty) return null;
    try {
      return AnalysisResult.decode(rows.first['json'] as String);
    } catch (_) {
      return null;
    }
  }

  Future<void> cacheAnalysis(String sentence, String? context, AnalysisResult a) async {
    await db.insert('analysis_cache', {
      'key': analysisKey(sentence, context),
      'sentence': sentence,
      'json': a.encode(),
      'created_at': DateTime.now().millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<int> clearAnalysisCache() => db.delete('analysis_cache');

  Future<int> analysisCacheCount() async {
    final r = await db.rawQuery('SELECT COUNT(*) c FROM analysis_cache');
    return (r.first['c'] as int?) ?? 0;
  }

  // ---------------- local error log (app-side errors for Reports) ----------------
  Future<void> logError({required String kind, int? httpStatus, String? message, String? endpoint}) async {
    await db.insert('error_log', {
      'time': DateTime.now().millisecondsSinceEpoch,
      'kind': kind,
      'http_status': httpStatus,
      'message': message,
      'endpoint': endpoint,
    });
    // keep the last 200
    await db.rawDelete('DELETE FROM error_log WHERE id NOT IN (SELECT id FROM error_log ORDER BY id DESC LIMIT 200)');
    _bump();
  }

  Future<List<ErrorEvent>> recentErrors({int limit = 30}) async {
    final rows = await db.query('error_log', orderBy: 'id DESC', limit: limit);
    return rows
        .map(
          (r) => ErrorEvent(
            kind: r['kind'] as String,
            time: DateTime.fromMillisecondsSinceEpoch(r['time'] as int),
            source: 'app',
            httpStatus: r['http_status'] as int?,
            message: r['message'] as String?,
            endpoint: r['endpoint'] as String?,
          ),
        )
        .toList();
  }

  Future<int> clearErrors() async {
    final n = await db.delete('error_log');
    _bump();
    return n;
  }
}
