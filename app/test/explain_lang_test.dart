// The Japanese-speaker side asks the server for explanations in Japanese: every call that gets notes, reasons,
// analysis or conversation text back carries explain_lang:"ja". The Persian side sends nothing (server default fa).
import 'dart:convert';
import 'dart:typed_data';

import 'package:crimson_noir/core/api/api_client.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/core/models/models.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

/// Records every request body and answers with an empty JSON object.
class _Recorder implements HttpClientAdapter {
  final List<RequestOptions> seen = [];
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    seen.add(options);
    return ResponseBody.fromString(jsonEncode({'ok': true}), 200, headers: {
      Headers.contentTypeHeader: ['application/json; charset=utf-8'],
    });
  }

  @override
  void close({bool force = false}) {}
}

Future<Map<String, Object?>> _bodies(AppSide side) async {
  AppSideController.I.debugSet(side);
  final rec = _Recorder();
  final api = ApiClient(
    config: StaticApiConfig('https://api.example.dev/', 't'),
    dio: Dio()..httpClientAdapter = rec,
    sleep: (_) async {},
    maxRetries: 0,
  );
  // The answers are empty, so parsing may fail after the request went out; only the request matters here.
  Future<void> call(Future<Object?> Function() f) async {
    try {
      await f();
    } catch (_) {}
  }

  await call(() => api.translate(TranslateRequest(text: 'سلام')));
  await call(() => api.analyze('猫が好き'));
  await call(() => api.explainWord('猫', reading: 'ねこ'));
  await call(() => api.converse({'text': 'こんにちは'}));
  return {
    for (final o in rec.seen) o.path.replaceFirst(RegExp(r'^https?://[^/]+'), ''): o.data is Map ? (o.data as Map)['explain_lang'] : '(no body)',
  };
}

void main() {
  tearDown(() => AppSideController.I.debugSet(AppSide.fa));

  test('Japanese side: translate, analyze, dictionary explain and converse send explain_lang "ja"', () async {
    final b = await _bodies(AppSide.ja);
    for (final path in ['/v1/translate', '/v1/analyze', '/v1/dictionary/explain', '/v1/converse']) {
      expect(b.keys.any((k) => k.endsWith(path)), isTrue, reason: 'no request to $path: ${b.keys}');
      expect(b.entries.firstWhere((e) => e.key.endsWith(path)).value, 'ja', reason: path);
    }
  });

  test('Persian side sends no explain_lang (server answers in Persian)', () async {
    final b = await _bodies(AppSide.fa);
    expect(b, isNotEmpty);
    for (final e in b.entries) {
      expect(e.value, isNull, reason: e.key);
    }
  });
}
