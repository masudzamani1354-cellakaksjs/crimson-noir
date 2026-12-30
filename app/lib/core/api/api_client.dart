import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';

import '../../features/course/course_store.dart' show CourseAge;
import '../mode/app_side.dart';
import '../models/models.dart';
import 'api_errors.dart';
import 'sse.dart';

/// Where the client reads its base URL and token from (settings, or a fake in tests).
abstract class ApiConfig {
  String get baseUrl;
  String? get token;
}

class StaticApiConfig implements ApiConfig {
  StaticApiConfig(this.baseUrl, [this.token]);
  @override
  final String baseUrl;
  @override
  final String? token;
}

/// The backend surface the UI depends on (an interface so tests can fake it).
abstract class CrimsonApi {
  Future<PingResult> ping();
  Future<HealthReport> health();
  Future<TranslationResult> translate(TranslateRequest req, {CancelToken? cancelToken});
  Future<AnalysisResult> analyze(String sentence, {String? context, CancelToken? cancelToken});

  /// [entry] is the offline JMdict entry ({kanji, kana, senses:[{glosses,pos,misc,...}], examples}); the
  /// backend refuses without it so the model cannot invent senses.
  Future<Map<String, dynamic>> explainWord(String word, {String? reading, Map<String, dynamic>? entry});
  Future<String> setup({required String setupCode, required String geminiKey});

  /// GET /v1/router — the server's model order and catalog.
  Future<ModelRouterConfig> routerConfig();

  /// PUT /v1/router — store a new order; null or empty resets to the server default.
  Future<ModelRouterConfig> setRouterOrder(List<String>? order);
}

/// POST /v1/readings: which candidate reading an ambiguous word has in its sentence
/// (features/readings/reading_resolver.dart). Separate from [CrimsonApi] so fakes need not grow.
abstract class ReadingsApi {
  Future<Map<String, dynamic>> readings(Map<String, dynamic> body);
}

/// POST /v1/tts (Gemini voices) and /v1/converse (conversation: transcript, translation, segments, ≥12 variants).
/// Separate from [CrimsonApi] so existing fakes need not grow.
abstract class VoiceApi {
  Future<Map<String, dynamic>> tts(Map<String, dynamic> body);
  Future<Map<String, dynamic>> converse(Map<String, dynamic> body);
}

/// «صداهای طبیعی‌تر» online: Microsoft Edge's neural voices through the backend (/v1/tts-neural, unofficial).
/// The learning tools (POST /v1/learn): split translation, deep meaning, tone lab, sentence DNA, Finglish.
abstract class LearnApi {
  Future<Map<String, dynamic>> learn(Map<String, dynamic> body, {CancelToken? cancelToken});
}

/// AI explanation of a proverb / کنایه / slang entry (POST /v1/explain_idiom): labelled as AI, may be wrong.
abstract class IdiomApi {
  Future<Map<String, dynamic>> explainIdiom(Map<String, dynamic> body);
}

/// «هوش مصنوعی» / 「AI」 (POST /v1/assistant): the in-scope AI helper (language, culture, laws content, study, the app).
abstract class AssistantApi {
  Future<Map<String, dynamic>> assistant(Map<String, dynamic> body);
}

/// «هوش مصنوعی» / 「AI」 streaming (POST /v1/assistant with "stream": true, server 1.7.7+): the answer arrives piece by
/// piece (delta events), then the whole answer (done). An older server answers with plain JSON: one done event.
/// Separate from [AssistantApi] so existing fakes need not grow.
abstract class AssistantStreamApi {
  Stream<AssistantStreamEvent> assistantStream(Map<String, dynamic> body, {CancelToken? cancelToken});
}

/// POST /v1/pron_feedback (server 1.7.0+): optional AI pronunciation feedback from a recording.
abstract class PronFeedbackApi {
  Future<Map<String, dynamic>> pronFeedback(Map<String, dynamic> body);
}

abstract class NeuralVoiceApi {
  Future<Map<String, dynamic>> ttsNeural(Map<String, dynamic> body);
}

typedef ErrorSink = void Function(ApiException e);

class ApiClient implements CrimsonApi, ReadingsApi, VoiceApi, NeuralVoiceApi, LearnApi, IdiomApi, AssistantApi, AssistantStreamApi, PronFeedbackApi {
  ApiClient({
    required this.config,
    Dio? dio,
    bool Function()? isDeviceOnline,
    Future<void> Function(Duration)? sleep,
    this.onError,
    this.onSuccess,
    this.maxRetries = 2,
    Random? random,
  }) : _dio = dio ?? Dio(),
       _isDeviceOnline = isDeviceOnline ?? (() => true),
       _sleep = sleep ?? Future<void>.delayed,
       _random = random ?? Random() {
    _dio.options
      ..connectTimeout = connectTimeout
      ..sendTimeout = const Duration(seconds: 30)
      ..receiveTimeout = const Duration(seconds: 60)
      ..responseType = ResponseType.json
      ..headers['Accept'] = 'application/json';
  }

  static const connectTimeout = Duration(seconds: 15);
  static const shortReceive = Duration(seconds: 60);
  static const longReceive = Duration(seconds: 120);

  final ApiConfig config;
  final Dio _dio;
  final bool Function() _isDeviceOnline;
  final Future<void> Function(Duration) _sleep;
  final Random _random;
  final ErrorSink? onError;
  final void Function()? onSuccess;
  final int maxRetries;

  /// Extra fields for /v1/translate (the romaji engine's ambiguous words as reading_queries, so the
  /// translation call also picks their readings), and a hook that receives the raw response.
  Future<Map<String, dynamic>> Function(TranslateRequest req)? translateExtras;
  void Function(Map<String, dynamic> json)? onTranslated;

  Dio get dio => _dio;

  /// Exponential backoff with jitter: ~0.8s, ~2.4s, ~7.2s …
  Duration backoff(int attempt) {
    final base = 800 * pow(3, attempt);
    final jitter = _random.nextInt(400);
    return Duration(milliseconds: base.toInt() + jitter);
  }

  /// Receive timeout scaled with text length (long texts are translated chunk by chunk on the server).
  static Duration receiveTimeoutFor(String text) {
    if (text.length <= 1500) return shortReceive;
    final chunks = (text.length / 1800).ceil();
    final secs = max(longReceive.inSeconds, chunks * 45);
    return Duration(seconds: min(secs, 300));
  }

  String _url(String path) {
    final b = config.baseUrl.trim();
    if (b.isEmpty) {
      throw ApiException(ApiErrorKind.notConfigured, endpoint: path);
    }
    final base = b.endsWith('/') ? b.substring(0, b.length - 1) : b;
    return '$base$path';
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Object? body,
    bool auth = true,
    Duration? receiveTimeout,
    CancelToken? cancelToken,
    int? retries,
  }) async {
    final maxTries = (retries ?? maxRetries) + 1;
    ApiException? last;
    for (var attempt = 0; attempt < maxTries; attempt++) {
      try {
        if (!_isDeviceOnline()) {
          throw ApiException(ApiErrorKind.offline, endpoint: path);
        }
        final headers = <String, dynamic>{'Content-Type': 'application/json; charset=utf-8'};
        final token = config.token;
        if (auth) {
          if (token == null || token.isEmpty) {
            throw ApiException(ApiErrorKind.unauthorized, endpoint: path, messageFa: 'توکن دسترسی هنوز وارد نشده است.');
          }
          headers['X-CN-Token'] = token;
        }
        final res = await _dio.request<dynamic>(
          _url(path),
          data: body,
          cancelToken: cancelToken,
          options: Options(method: method, headers: headers, receiveTimeout: receiveTimeout),
        );
        final data = res.data;
        if (data is Map) {
          onSuccess?.call();
          final m = data.cast<String, dynamic>();
          if (m['error'] is Map) {
            // Defensive: an error object inside a 2xx answer.
            throw classifyResponse(res.statusCode, m, endpoint: path);
          }
          return m;
        }
        if (data is String && data.toLowerCase().contains('<html')) {
          throw ApiException(
            ApiErrorKind.serverUnreachable,
            httpStatus: res.statusCode,
            endpoint: path,
            messageRaw: 'HTML page instead of API JSON (filter/captive portal?)',
          );
        }
        throw ApiException(ApiErrorKind.badOutput, httpStatus: res.statusCode, endpoint: path, messageRaw: 'non-JSON body');
      } on DioException catch (e) {
        last = classifyDioError(e, deviceOnline: _isDeviceOnline());
      } on ApiException catch (e) {
        last = e;
      }
      final kind = last.kind;
      final canRetry = kind.isTransient && attempt < maxTries - 1;
      if (!canRetry) break;
      await _sleep(backoff(attempt));
    }
    final err = last!;
    if (err.kind != ApiErrorKind.cancelled) onError?.call(err);
    throw err;
  }

  @override
  Future<PingResult> ping() async {
    final sw = Stopwatch()..start();
    final j = await _request('GET', '/v1/ping', auth: false, retries: 0, receiveTimeout: const Duration(seconds: 15));
    sw.stop();
    return PingResult(
      ok: j['ok'] == true,
      version: j['version']?.toString(),
      time: j['time']?.toString(),
      latencyMs: sw.elapsedMilliseconds,
    );
  }

  @override
  Future<HealthReport> health() async {
    final j = await _request('GET', '/v1/health', retries: 0, receiveTimeout: const Duration(seconds: 45));
    return HealthReport.fromJson(j);
  }

  /// Japanese-speaker side: the server writes its explanations (notes, reasons, analysis, dictionary notes,
  /// conversation notes, warnings) in Japanese. Persian side: nothing is sent, the server answers in Persian.
  Map<String, dynamic> get _explainLang => isJaSide ? const {'explain_lang': 'ja'} : const {};

  @override
  Future<TranslationResult> translate(TranslateRequest req, {CancelToken? cancelToken}) async {
    var extras = const <String, dynamic>{};
    try {
      extras = await translateExtras?.call(req) ?? const {};
    } catch (_) {
      /* reading queries are optional */
    }
    final j = await _request(
      'POST',
      '/v1/translate',
      body: {...req.toJson(), ...extras, ..._explainLang},
      receiveTimeout: receiveTimeoutFor(req.text),
      cancelToken: cancelToken,
      // A long text that timed out is retried once only, to save quota.
      retries: req.isLong ? 1 : maxRetries,
    );
    final r = TranslationResult.fromJson(j);
    try {
      onTranslated?.call(j);
    } catch (_) {}
    if (r.chunks.isEmpty &&
        (r.translationNatural == null || r.translationNatural!.trim().isEmpty) &&
        (r.japaneseText == null || r.japaneseText!.trim().isEmpty)) {
      final e = ApiException(ApiErrorKind.badOutput, endpoint: '/v1/translate', messageRaw: 'empty translation');
      onError?.call(e);
      throw e;
    }
    return r;
  }

  @override
  Future<AnalysisResult> analyze(String sentence, {String? context, CancelToken? cancelToken}) async {
    final j = await _request(
      'POST',
      '/v1/analyze',
      body: {'sentence': sentence, if (context != null && context.isNotEmpty) 'context': context, ..._explainLang},
      receiveTimeout: const Duration(seconds: 90),
      cancelToken: cancelToken,
    );
    return AnalysisResult.fromJson(j);
  }

  @override
  Future<Map<String, dynamic>> explainWord(String word, {String? reading, Map<String, dynamic>? entry}) {
    return _request(
      'POST',
      '/v1/dictionary/explain',
      receiveTimeout: const Duration(seconds: 60),
      body: {'word': word, if (reading != null && reading.isNotEmpty) 'reading': reading, 'entry': ?entry, ..._explainLang},
    );
  }

  @override
  Future<ModelRouterConfig> routerConfig() async {
    final j = await _request('GET', '/v1/router', retries: 1, receiveTimeout: const Duration(seconds: 20));
    return ModelRouterConfig.fromJson(j);
  }

  @override
  Future<ModelRouterConfig> setRouterOrder(List<String>? order) async {
    final j = await _request('PUT', '/v1/router', body: {'order': (order == null || order.isEmpty) ? null : order}, retries: 0, receiveTimeout: const Duration(seconds: 20));
    return ModelRouterConfig.fromJson(j);
  }

  @override
  Future<Map<String, dynamic>> readings(Map<String, dynamic> body) => _request(
    'POST',
    '/v1/readings',
    body: body,
    receiveTimeout: const Duration(seconds: 60),
    retries: 1,
  );

  @override
  Future<Map<String, dynamic>> tts(Map<String, dynamic> body) =>
      _request('POST', '/v1/tts', body: body, receiveTimeout: const Duration(seconds: 70), retries: 0);

  @override
  Future<Map<String, dynamic>> ttsNeural(Map<String, dynamic> body) =>
      _request('POST', '/v1/tts-neural', body: body, receiveTimeout: const Duration(seconds: 20), retries: 0);

  @override
  Future<Map<String, dynamic>> learn(Map<String, dynamic> body, {CancelToken? cancelToken}) =>
      _request('POST', '/v1/learn', body: body, receiveTimeout: const Duration(seconds: 100), retries: 1, cancelToken: cancelToken);

  @override
  Future<Map<String, dynamic>> explainIdiom(Map<String, dynamic> body) =>
      _request('POST', '/v1/explain_idiom', body: body, receiveTimeout: const Duration(seconds: 60), retries: 1);

  @override
  Future<Map<String, dynamic>> assistant(Map<String, dynamic> body) =>
      _request('POST', '/v1/assistant', body: {...body, if (CourseAge.apiFieldFor(isJaSide ? AppSide.ja : AppSide.fa) case final a?) 'age_group': a}, receiveTimeout: const Duration(seconds: 60), retries: 1);

  @override
  Stream<AssistantStreamEvent> assistantStream(Map<String, dynamic> body, {CancelToken? cancelToken}) async* {
    const path = '/v1/assistant';
    ApiException fail(ApiException e) {
      if (e.kind != ApiErrorKind.cancelled) onError?.call(e);
      return e;
    }

    if (!_isDeviceOnline()) throw fail(ApiException(ApiErrorKind.offline, endpoint: path));
    final token = config.token;
    if (token == null || token.isEmpty) throw fail(ApiException(ApiErrorKind.unauthorized, endpoint: path, messageFa: 'توکن دسترسی هنوز وارد نشده است.'));
    Response<ResponseBody> res;
    try {
      res = await _dio.request<ResponseBody>(
        _url(path),
        data: {...body, 'stream': true, if (CourseAge.apiFieldFor(isJaSide ? AppSide.ja : AppSide.fa) case final a?) 'age_group': a},
        cancelToken: cancelToken,
        options: Options(
          method: 'POST',
          responseType: ResponseType.stream,
          receiveTimeout: const Duration(seconds: 60),
          validateStatus: (_) => true,
          headers: {'Content-Type': 'application/json; charset=utf-8', 'Accept': 'text/event-stream, application/json', 'X-CN-Token': token},
        ),
      );
    } on DioException catch (e) {
      throw fail(classifyDioError(e, deviceOnline: _isDeviceOnline()));
    }
    final rb = res.data;
    if (rb == null) throw fail(ApiException(ApiErrorKind.badOutput, httpStatus: res.statusCode, endpoint: path, messageRaw: 'empty body'));
    final ct = res.headers.value('content-type') ?? '';
    try {
      if (!ct.startsWith('text/event-stream')) {
        // an error before the first word (JSON with its status), or an older server that does not stream
        final bytes = <int>[];
        await for (final c in rb.stream) {
          bytes.addAll(c);
        }
        final txt = utf8.decode(bytes, allowMalformed: true);
        Object? j;
        try {
          j = jsonDecode(txt);
        } catch (_) {}
        if (j is Map && (res.statusCode ?? 0) < 300 && j['error'] == null) {
          onSuccess?.call();
          yield AssistantStreamEvent.done(j.cast<String, dynamic>());
          return;
        }
        if (j is! Map && txt.toLowerCase().contains('<html')) {
          throw ApiException(ApiErrorKind.serverUnreachable, httpStatus: res.statusCode, endpoint: path, messageRaw: 'HTML page instead of API JSON (filter/captive portal?)');
        }
        throw classifyResponse(res.statusCode, j is Map ? j : const <String, dynamic>{}, endpoint: path);
      }
      onSuccess?.call();
      final dec = SseDecoder();
      await for (final text in rb.stream.cast<List<int>>().transform(const Utf8Decoder(allowMalformed: true))) {
        for (final ev in dec.add(text)) {
          if (ev.isError) throw classifyResponse(502, ev.data, endpoint: path);
          yield ev;
        }
      }
      for (final ev in dec.close()) {
        if (ev.isError) throw classifyResponse(502, ev.data, endpoint: path);
        yield ev;
      }
    } on ApiException catch (e) {
      throw fail(e);
    } on DioException catch (e) {
      throw fail(classifyDioError(e, deviceOnline: _isDeviceOnline()));
    }
  }

  @override
  Future<Map<String, dynamic>> pronFeedback(Map<String, dynamic> body) =>
      _request('POST', '/v1/pron_feedback', body: body, receiveTimeout: const Duration(seconds: 60), retries: 0);

  @override
  Future<Map<String, dynamic>> converse(Map<String, dynamic> body) =>
      _request('POST', '/v1/converse', body: {...body, ..._explainLang}, receiveTimeout: const Duration(seconds: 90), retries: 1);

  @override
  Future<String> setup({required String setupCode, required String geminiKey}) async {
    final j = await _request(
      'POST',
      '/v1/setup',
      body: {'setup_code': setupCode, 'gemini_key': geminiKey},
      // Rotation of the key is allowed with an existing token; first setup has none.
      auth: (config.token ?? '').isNotEmpty,
      retries: 0,
    );
    final t = j['access_token']?.toString();
    if (t == null || t.isEmpty) {
      throw ApiException(ApiErrorKind.badOutput, endpoint: '/v1/setup', messageRaw: 'no access_token');
    }
    return t;
  }
}
