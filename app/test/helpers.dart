import 'dart:async';
import 'dart:io';

import 'package:crimson_noir/core/api/api_client.dart';
import 'package:crimson_noir/core/api/api_errors.dart';
import 'package:crimson_noir/core/connectivity/connectivity_service.dart';
import 'package:crimson_noir/core/models/models.dart';
import 'package:crimson_noir/core/offline_queue.dart';
import 'package:crimson_noir/core/services.dart';
import 'package:crimson_noir/core/storage/app_database.dart';
import 'package:crimson_noir/core/storage/settings_store.dart';
import 'package:crimson_noir/core/widgets/ja_text.dart';
import 'package:crimson_noir/romaji/romaji_engine.dart';
import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Map<String, dynamic> sampleResultJson(String text, {String direction = 'ja-fa'}) => {
  'request_id': 'r-${text.hashCode}',
  'detected': direction == 'fa-ja' ? 'fa' : 'ja',
  'direction': direction,
  'source_text': text,
  'chunks': [
    {
      'index': 0,
      'source': text,
      'translation_natural': direction == 'fa-ja' ? 'こんにちは。' : 'سلام، حالت چطوره؟',
      'translation_literal': null,
      'notes_fa': ['یادداشت آزمایشی'],
    },
  ],
  'translation_natural': direction == 'fa-ja' ? 'こんにちは。' : 'سلام، حالت چطوره؟',
  'translation_literal': null,
  'japanese_text': direction == 'fa-ja' ? 'こんにちは。' : text,
  'uncertainty': [],
  'qa': {'all_chunks_returned': true, 'length_ratio': 1.1, 'warnings_fa': []},
  'provider': {'id': 'gemini', 'model': 'gemini-3.1-flash-lite'},
  'cached': false,
};

/// Scriptable fake backend.
class FakeApi implements CrimsonApi {
  final List<TranslateRequest> translateCalls = [];
  final List<String> analyzeCalls = [];

  /// When set, translate() throws this kind (once per entry, then succeeds) — FIFO.
  final List<ApiErrorKind> failQueue = [];
  ApiErrorKind? alwaysFail;
  Completer<void>? gate;

  @override
  Future<TranslationResult> translate(TranslateRequest req, {CancelToken? cancelToken}) async {
    translateCalls.add(req);
    if (gate != null) await gate!.future;
    if (alwaysFail != null) throw ApiException(alwaysFail!);
    if (failQueue.isNotEmpty) throw ApiException(failQueue.removeAt(0));
    return TranslationResult.fromJson(sampleResultJson(req.text, direction: req.direction == TranslateDirection.faJa ? 'fa-ja' : 'ja-fa'));
  }

  @override
  Future<AnalysisResult> analyze(String sentence, {String? context, CancelToken? cancelToken}) async {
    analyzeCalls.add(sentence);
    return AnalysisResult.fromJson({
      'words': [
        {'surface': 'こんにちは', 'reading_kana': 'コンニチハ', 'romaji': 'konnichiwa', 'meaning_fa': 'سلام', 'grammar_role_fa': 'حرف ندا'},
      ],
      'alternatives': [
        {'style': 'casual', 'japanese': 'やあ', 'romaji': 'yaa', 'persian': 'سلام', 'difference_fa': 'خودمانی', 'frequency': 'common'},
      ],
      'most_natural_style': 'casual',
    });
  }

  @override
  Future<Map<String, dynamic>> explainWord(String word, {String? reading, Map<String, dynamic>? entry}) async => {};

  @override
  Future<HealthReport> health() async => HealthReport(overall: 'ok');

  @override
  Future<PingResult> ping() async => PingResult(ok: true, latencyMs: 5);

  @override
  Future<String> setup({required String setupCode, required String geminiKey}) async => 'tok';
}

class TestEnv {
  TestEnv(this.services, this.api, this.deviceChanges);
  final AppServices services;
  final FakeApi api;
  final StreamController<bool> deviceChanges;
}

/// Builds AppServices with fakes: in-memory SQLite (no isolate), mock prefs, fake connectivity.
Future<TestEnv> buildTestEnv({bool online = true, Map<String, Object> prefs = const {}}) async {
  sqfliteFfiInit();
  SharedPreferences.setMockInitialValues({'base_url': 'https://example.workers.dev', ...prefs});
  final secrets = MemorySecretStore()..data['access_token'] = 'test-token';
  final sp = await SharedPreferences.getInstance();
  final settings = SettingsStore(sp, secrets);
  await settings.setToken('test-token');
  final dir = await Directory.systemTemp.createTemp('cn_test');
  final db = await AppDatabase.open(factory: databaseFactoryFfiNoIsolate, path: '${dir.path}/t.db');
  final changes = StreamController<bool>.broadcast();
  final conn = ConnectivityService(
    deviceOnlineChanges: changes.stream,
    checkDeviceOnline: () async => online,
    pingInterval: const Duration(hours: 1),
  );
  final api = FakeApi();
  conn.pinger = () async => true;
  final queue = TranslationQueue(db: db, api: api, connectivity: conn);
  final s = AppServices(settings: settings, db: db, connectivity: conn, api: api, queue: queue);
  AppServices.instance = s;
  await queue.init();
  await conn.start();
  // let the start-up ping (and its empty queue pass) finish
  await Future<void>.delayed(const Duration(milliseconds: 50));
  RomajiMemo.clear();
  RomajiMemo.converter = (ja) async => RomajiResult(
    romaji: 'romaji',
    tokens: [RomajiToken(surface: ja, reading: null, romaji: 'romaji')],
    hasUncertain: false,
  );
  return TestEnv(s, api, changes);
}
