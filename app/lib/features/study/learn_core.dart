// Shared plumbing of the learning tools (split translation, furigana, deep meaning, flashcards, tone lab, sentence
// DNA), for BOTH directions:
//   LearnerSide — who is learning: a Persian speaker learning Japanese (fa, the default) or a Japanese speaker
//                 learning Persian (ja). Explanations come back in the learner's own language; the tool screens
//                 label themselves in that language too ([L.t]).
//   LearnCache  — every answer of /v1/learn kept on the device (SQLite, LRU 600), so a result opens again
//                 instantly and offline.
//   LearnService — cache → server (one request per key in flight) → cache; JSON decoded off the UI thread.
import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_errors.dart';
import '../../core/mode/app_side.dart';
import '../../core/off_main.dart';
import '../../core/services.dart';

enum LearnerSide { fa, ja }

extension LearnerSideX on LearnerSide {
  /// The learner's own language code (explanations).
  String get l1 => this == LearnerSide.fa ? 'fa' : 'ja';

  /// The language being learned.
  String get target => this == LearnerSide.fa ? 'ja' : 'fa';
  String get labelFa => this == LearnerSide.fa ? 'فارسی‌زبان ← ژاپنی' : 'ژاپنی‌زبان ← فارسی';
  String get labelJa => this == LearnerSide.fa ? 'ペルシア語話者 → 日本語' : '日本語話者 → ペルシア語';
}

/// Learner side of the learning tools = the app side («کشوهای جدا», core/mode/app_side.dart). The tools have no
/// switch of their own; this notifier only mirrors [AppSideController] so existing tool code keeps reading
/// `LearnPrefs.side`.
class LearnPrefs {
  LearnPrefs._();
  static final ValueNotifier<LearnerSide> side = ValueNotifier(_fromApp());
  static bool _hooked = false;

  static LearnerSide _fromApp() => AppSideController.I.value == AppSide.ja ? LearnerSide.ja : LearnerSide.fa;

  static Future<void> load() async {
    if (!_hooked) {
      _hooked = true;
      AppSideController.I.addListener(() => side.value = _fromApp());
    }
    side.value = _fromApp();
  }

  /// Changes the whole app's side (only Settings and the first-run picker call this).
  static Future<void> setSide(LearnerSide s) async {
    side.value = s;
    await AppSideController.I.set(s == LearnerSide.ja ? AppSide.ja : AppSide.fa);
  }
}

/// Label in the learner's language: Persian for Persian speakers, Japanese for Japanese speakers.
class L {
  L._();
  static String t(String fa, String ja) => LearnPrefs.side.value == LearnerSide.ja ? ja : fa;
  static bool get ja => LearnPrefs.side.value == LearnerSide.ja;
}

/// Which script a text is mostly in ('ja', 'fa' or null).
String? detectLang(String s) {
  final ja = RegExp(r'[\u3040-\u30ff\u3400-\u9fff]').allMatches(s).length;
  final fa = RegExp(r'[\u0600-\u06ff]').allMatches(s).length;
  if (ja == 0 && fa == 0) return null;
  return ja >= fa ? 'ja' : 'fa';
}

/// Device-side cache of /v1/learn answers (one row per feature + text + direction).
class LearnCache {
  LearnCache._(this._db) {
    _db.execute('CREATE TABLE IF NOT EXISTS learn(k TEXT PRIMARY KEY, feature TEXT NOT NULL, json TEXT NOT NULL, at INTEGER NOT NULL)');
    _db.execute('CREATE INDEX IF NOT EXISTS learn_at ON learn(at)');
  }
  final Database _db;
  static const maxRows = 600;

  static LearnCache? _i;
  static Future<LearnCache>? _opening;
  static Future<LearnCache> open() async {
    final i = _i;
    if (i != null) return i;
    return _opening ??= () async {
      final dir = await getApplicationSupportDirectory();
      return _i = LearnCache._(sqlite3.open('${dir.path}/learn_cache.sqlite'));
    }()
        .catchError((Object e) {
      _opening = null;
      throw e;
    });
  }

  @visibleForTesting
  static LearnCache inMemory() {
    LearnService.I.debugClearMemory();
    return _i = LearnCache._(sqlite3.openInMemory());
  }
  @visibleForTesting
  static void debugReset() {
    LearnService.I.debugClearMemory();
    _i = null;
    _opening = null;
  }

  static String key(String feature, String text, String lang, String learner, [String? context]) =>
      sha1.convert(utf8.encode('$feature|$lang|$learner|$text|${context ?? ''}')).toString();

  String? get(String k) {
    final r = _db.select('SELECT json FROM learn WHERE k = ?', [k]);
    if (r.isEmpty) return null;
    _db.execute('UPDATE learn SET at = ? WHERE k = ?', [DateTime.now().millisecondsSinceEpoch, k]);
    return r.first['json'] as String;
  }

  void put(String k, String feature, String json) {
    _db.execute('INSERT OR REPLACE INTO learn VALUES(?, ?, ?, ?)', [k, feature, json, DateTime.now().millisecondsSinceEpoch]);
    final n = _db.select('SELECT count(*) AS n FROM learn').first['n'] as int;
    if (n > maxRows) _db.execute('DELETE FROM learn WHERE k IN (SELECT k FROM learn ORDER BY at LIMIT ?)', [n - maxRows]);
  }

  int get length => _db.select('SELECT count(*) AS n FROM learn').first['n'] as int;
}

class LearnResult {
  LearnResult(this.json, {this.cached = false, this.offline = false});
  final Map<String, dynamic> json;
  final bool cached;

  /// Served from the device cache because the server could not be reached.
  final bool offline;
}

class LearnService {
  LearnService._();
  static final LearnService I = LearnService._();

  /// Tests: the API (defaults to the app's client when it implements [LearnApi]).
  LearnApi? apiOverride;
  LearnApi? get _api {
    if (apiOverride != null) return apiOverride;
    if (!AppServices.isReady) return null;
    final a = AppServices.I.api;
    return a is LearnApi ? a as LearnApi : null;
  }

  final SingleFlight<String, LearnResult> _flight = SingleFlight();

  /// Decoded answers of this session (most recent last), so a result opened again (a DNA sheet reopened, the same
  /// lesson line) paints in the first frame: no SQLite read, no JSON decode, no skeleton flash.
  final Map<String, LearnResult> _mem = {};
  static const memEntries = 48;

  void _remember(String k, LearnResult r) {
    _mem.remove(k);
    if (_mem.length >= memEntries) _mem.remove(_mem.keys.first);
    _mem[k] = r;
  }

  /// The answer already decoded in this session, or null (synchronous; never touches the disk or the network).
  LearnResult? peek(String feature, String text, {required String lang, required String learner, String? context}) {
    final k = LearnCache.key(feature, text, lang, learner, context);
    final r = _mem.remove(k);
    if (r == null) return null;
    _mem[k] = r;
    return LearnResult(r.json, cached: true);
  }

  @visibleForTesting
  void debugClearMemory() => _mem.clear();

  /// Cached answer only (no network), or null.
  Future<LearnResult?> cachedOnly(String feature, String text, {required String lang, required String learner, String? context}) async {
    try {
      final c = await LearnCache.open();
      final hit = c.get(LearnCache.key(feature, text, lang, learner, context));
      if (hit == null) return null;
      return LearnResult(((await OffMain.decodeJson(hit)) as Map).cast<String, dynamic>(), cached: true);
    } catch (_) {
      return null;
    }
  }

  /// The answer for [feature] on [text]: device cache first, then the server. [refresh] skips the device cache.
  Future<LearnResult> fetch(String feature, String text, {required String lang, required String learner, String? context, bool refresh = false}) {
    final k = LearnCache.key(feature, text, lang, learner, context);
    if (!refresh) {
      final m = _mem[k];
      if (m != null) return Future.value(LearnResult(m.json, cached: true));
    }
    return _flight(k, () async {
      final r = await _fetch(k, feature, text, lang: lang, learner: learner, context: context, refresh: refresh);
      if (!r.offline) _remember(k, r);
      return r;
    });
  }

  Future<LearnResult> _fetch(String k, String feature, String text, {required String lang, required String learner, String? context, bool refresh = false}) async {
    {
      LearnCache? cache;
      try {
        cache = await LearnCache.open();
      } catch (_) {}
      if (!refresh && cache != null) {
        final hit = cache.get(k);
        if (hit != null) return LearnResult(((await OffMain.decodeJson(hit)) as Map).cast<String, dynamic>(), cached: true);
      }
      final api = _api;
      if (api == null) throw ApiException(ApiErrorKind.notConfigured, endpoint: '/v1/learn');
      try {
        final j = await api.learn({'feature': feature, 'text': text, 'lang': lang, 'learner': learner, 'context': ?context});
        j.remove('request_id');
        j.remove('router_events');
        cache?.put(k, feature, jsonEncode(j));
        return LearnResult(j, cached: j['cached'] == true);
      } on ApiException catch (e) {
        // offline / server down: an older answer for the same text still helps
        if (cache != null && (e.kind == ApiErrorKind.offline || e.kind.isTransient)) {
          final hit = cache.get(k);
          if (hit != null) return LearnResult(((await OffMain.decodeJson(hit)) as Map).cast<String, dynamic>(), cached: true, offline: true);
        }
        rethrow;
      }
    }
  }
}

// ------------------------------------------------------------------------------------------- small json helpers
String js(Object? v) => v is String ? v : (v == null ? '' : '$v');
List<Map<String, dynamic>> jl(Object? v) => v is List ? [for (final x in v) if (x is Map) x.cast<String, dynamic>()] : const [];
List<String> jss(Object? v) => v is List ? [for (final x in v) if (x is String && x.trim().isNotEmpty) x] : const [];
(int, int)? jspan(Object? v) => v is List && v.length == 2 && v[0] is num && v[1] is num ? ((v[0] as num).toInt(), (v[1] as num).toInt()) : null;
