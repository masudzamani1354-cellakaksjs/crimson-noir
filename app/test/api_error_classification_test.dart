import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crimson_noir/core/api/api_client.dart';
import 'package:crimson_noir/core/api/api_errors.dart';
import 'package:crimson_noir/core/models/models.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

DioException dioErr(DioExceptionType t, {Object? error, int? status, Object? data}) {
  final ro = RequestOptions(path: '/v1/translate');
  return DioException(
    requestOptions: ro,
    type: t,
    error: error,
    response: status == null ? null : Response(requestOptions: ro, statusCode: status, data: data),
  );
}

/// A scripted adapter: each call pops the next step (a Response body+status, or an exception to throw).
class ScriptAdapter implements HttpClientAdapter {
  ScriptAdapter(this.steps);
  final List<Object> steps; // (int status, Object body) records, or Exception
  int calls = 0;
  final List<RequestOptions> seen = [];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    seen.add(options);
    final step = steps[calls < steps.length ? calls : steps.length - 1];
    calls++;
    if (step is Exception) throw step;
    final (status, body) = step as (int, Object);
    final isString = body is String;
    return ResponseBody.fromString(
      isString ? body : jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [isString ? 'text/html' : 'application/json; charset=utf-8'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

ApiClient client(ScriptAdapter a, {bool online = true, List<Duration>? sleeps, List<ApiException>? errors, String? token = 't'}) {
  final dio = Dio()..httpClientAdapter = a;
  return ApiClient(
    config: StaticApiConfig('https://api.example.dev/', token),
    dio: dio,
    isDeviceOnline: () => online,
    sleep: (d) async => sleeps?.add(d),
    onError: (e) => errors?.add(e),
  );
}

void main() {
  group('classifyDioError', () {
    test('connection error while device online → server_unreachable (VPN/filter)', () {
      expect(classifyDioError(dioErr(DioExceptionType.connectionError), deviceOnline: true).kind, ApiErrorKind.serverUnreachable);
    });
    test('connection error while device offline → offline', () {
      expect(classifyDioError(dioErr(DioExceptionType.connectionError), deviceOnline: false).kind, ApiErrorKind.offline);
    });
    test('DNS failure (SocketException) → server_unreachable', () {
      final e = dioErr(DioExceptionType.unknown, error: const SocketException('Failed host lookup: api.example.dev'));
      expect(classifyDioError(e, deviceOnline: true).kind, ApiErrorKind.serverUnreachable);
    });
    test('TLS handshake failure → server_unreachable', () {
      final e = dioErr(DioExceptionType.unknown, error: const HandshakeException('Connection terminated during handshake'));
      expect(classifyDioError(e, deviceOnline: true).kind, ApiErrorKind.serverUnreachable);
    });
    test('bad certificate → server_unreachable', () {
      expect(classifyDioError(dioErr(DioExceptionType.badCertificate), deviceOnline: true).kind, ApiErrorKind.serverUnreachable);
    });
    test('connect timeout → server_unreachable, receive timeout → timeout', () {
      expect(classifyDioError(dioErr(DioExceptionType.connectionTimeout), deviceOnline: true).kind, ApiErrorKind.serverUnreachable);
      expect(classifyDioError(dioErr(DioExceptionType.receiveTimeout), deviceOnline: true).kind, ApiErrorKind.timeout);
    });
    test('cancel → cancelled', () {
      expect(classifyDioError(dioErr(DioExceptionType.cancel), deviceOnline: true).kind, ApiErrorKind.cancelled);
    });
    test('backend error body wins over HTTP status', () {
      final e = classifyDioError(
        dioErr(
          DioExceptionType.badResponse,
          status: 502,
          data: {
            'error': {
              'kind': 'invalid_key',
              'message_fa': 'کلید نامعتبر',
              'fix_fa': 'کلید تازه بسازید',
              'message_raw': '400 API_KEY_INVALID',
            },
          },
        ),
        deviceOnline: true,
      );
      expect(e.kind, ApiErrorKind.invalidKey);
      expect(e.httpStatus, 502);
      expect(e.displayFa, 'کلید نامعتبر');
      expect(e.displayFixFa, 'کلید تازه بسازید');
    });
    test('every backend kind maps', () {
      for (final k in [
        'unauthorized',
        'no_key',
        'invalid_key',
        'quota_exhausted',
        'model_overloaded',
        'region_blocked',
        'safety_block',
        'timeout',
        'bad_output',
        'upstream_unreachable',
        'bad_request',
      ]) {
        final e = classifyResponse(500, {
          'error': {'kind': k},
        });
        expect(e.kind.code, k);
      }
    });
    test('status fallbacks without a body', () {
      expect(classifyResponse(401, null).kind, ApiErrorKind.unauthorized);
      expect(classifyResponse(429, '').kind, ApiErrorKind.quotaExhausted);
      expect(classifyResponse(503, null).kind, ApiErrorKind.modelOverloaded);
      expect(classifyResponse(504, null).kind, ApiErrorKind.timeout);
      expect(classifyResponse(522, null).kind, ApiErrorKind.serverUnreachable);
      expect(classifyResponse(418, null).kind, ApiErrorKind.unknown);
    });
    test('HTML page instead of JSON (filtering page) → server_unreachable', () {
      expect(classifyResponse(403, '<!DOCTYPE html><html><body>blocked</body></html>').kind, ApiErrorKind.serverUnreachable);
    });
    test('every kind has Persian title, reason and (mostly) a fix', () {
      for (final k in ApiErrorKind.values) {
        expect(k.titleFa, isNotEmpty);
        expect(k.reasonFa, isNotEmpty);
      }
      expect(ApiErrorKind.serverUnreachable.reasonFa, contains('فیلترشکن'));
    });
  });

  group('ApiClient retry/backoff', () {
    final okBody = {'ok': true, 'version': '1', 'time': 'x'};

    test('retries transient 503 with backoff, then succeeds', () async {
      final a = ScriptAdapter([
        (
          503,
          {
            'error': {'kind': 'model_overloaded'},
          },
        ),
        (
          503,
          {
            'error': {'kind': 'model_overloaded'},
          },
        ),
        (200, {'words': [], 'alternatives': []}),
      ]);
      final sleeps = <Duration>[];
      final errors = <ApiException>[];
      final r = await client(a, sleeps: sleeps, errors: errors).analyze('文');
      expect(r.words, isEmpty);
      expect(a.calls, 3);
      expect(sleeps.length, 2);
      expect(sleeps[1] > sleeps[0], isTrue, reason: 'exponential backoff');
      expect(errors, isEmpty, reason: 'recovered errors are not reported');
    });

    test('retries connection failures (SocketException) and reports server_unreachable', () async {
      final a = ScriptAdapter([const SocketException('Connection refused')]);
      final errors = <ApiException>[];
      await expectLater(
        client(a, errors: errors).analyze('文'),
        throwsA(isA<ApiException>().having((e) => e.kind, 'kind', ApiErrorKind.serverUnreachable)),
      );
      expect(a.calls, 3, reason: '1 try + 2 retries');
      expect(errors.single.kind, ApiErrorKind.serverUnreachable);
    });

    test('does not retry non-transient errors (401, 429)', () async {
      for (final step in [
        (
          401,
          {
            'error': {'kind': 'unauthorized'},
          },
        ),
        (
          429,
          {
            'error': {'kind': 'quota_exhausted'},
          },
        ),
      ]) {
        final a = ScriptAdapter([step]);
        await expectLater(client(a).analyze('文'), throwsA(isA<ApiException>()));
        expect(a.calls, 1);
      }
    });

    test('offline device: no request at all, kind offline', () async {
      final a = ScriptAdapter([(200, okBody)]);
      await expectLater(
        client(a, online: false).health(),
        throwsA(isA<ApiException>().having((e) => e.kind, 'kind', ApiErrorKind.offline)),
      );
      expect(a.calls, 0);
    });

    test('sends X-CN-Token on authed calls, none on ping', () async {
      final a = ScriptAdapter([
        (200, okBody),
        (200, {'overall': 'ok', 'providers': []}),
      ]);
      final c = client(a);
      await c.ping();
      await c.health();
      expect(a.seen[0].headers.containsKey('X-CN-Token'), isFalse);
      expect(a.seen[1].headers['X-CN-Token'], 't');
      expect(a.seen[1].uri.toString(), 'https://api.example.dev/v1/health');
    });

    test('missing token → unauthorized without a request', () async {
      final a = ScriptAdapter([(200, okBody)]);
      await expectLater(
        client(a, token: null).health(),
        throwsA(isA<ApiException>().having((e) => e.kind, 'kind', ApiErrorKind.unauthorized)),
      );
      expect(a.calls, 0);
    });

    test('HTML 200 page (captive portal) → server_unreachable', () async {
      final a = ScriptAdapter([(200, '<html><body>portal</body></html>')]);
      await expectLater(client(a).health(), throwsA(isA<ApiException>().having((e) => e.kind, 'kind', ApiErrorKind.serverUnreachable)));
    });

    test('long texts get a long receive timeout', () {
      expect(ApiClient.receiveTimeoutFor('短い'), ApiClient.shortReceive);
      expect(ApiClient.receiveTimeoutFor('あ' * 4000).inSeconds, greaterThanOrEqualTo(120));
      expect(ApiClient.connectTimeout, const Duration(seconds: 15));
    });

    test('translate parses the contract and keeps failed chunks', () async {
      final a = ScriptAdapter([
        (
          200,
          {
            'direction': 'ja-fa',
            'source_text': 'A\n\nB',
            'chunks': [
              {'index': 1, 'source': 'B', 'translation_natural': null, 'notes_fa': []},
              {
                'index': 0,
                'source': 'A',
                'translation_natural': 'الف',
                'notes_fa': ['n'],
              },
            ],
            'translation_natural': 'الف',
            'qa': {
              'all_chunks_returned': false,
              'warnings_fa': ['بخش ۲ ترجمه نشد'],
            },
          },
        ),
      ]);
      final r = await client(a).translate(TranslateRequest(text: 'A\n\nB'));
      expect(r.chunks.first.index, 0);
      expect(r.failedChunks, 1);
      expect(r.qa.allChunksReturned, isFalse);
      expect(r.japanese, 'A\n\nB');
    });
  });
}
