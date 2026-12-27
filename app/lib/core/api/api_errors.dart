import 'dart:io';

import 'package:dio/dio.dart';

import '../mode/app_side.dart';

/// Error kinds shared with the backend (see ARCHITECTURE.md "Error kinds").
enum ApiErrorKind {
  offline(
    'offline',
    'اینترنت قطع است',
    'دستگاه به هیچ شبکه‌ای وصل نیست.',
    'وای‌فای یا داده‌ی همراه را روشن کنید. متن شما ذخیره شده و پس از اتصال خودکار ارسال می‌شود.',
  ),
  serverUnreachable(
    'server_unreachable',
    'سرور در دسترس نیست',
    'سرور در دسترس نیست — احتمالاً فیلترشکن خاموش است یا قطع شده (خطای DNS/TLS/اتصال).',
    'فیلترشکن را روشن یا عوض کنید و دوباره «آزمایش» را بزنید. اگر مشکل ماند، نشانی سرور را در تنظیمات بررسی کنید.',
  ),
  unauthorized(
    'unauthorized',
    'توکن دسترسی نامعتبر است',
    'سرور توکن دسترسی این دستگاه را نپذیرفت.',
    'در تنظیمات، توکن دسترسی را درست وارد کنید یا راه‌اندازی اولیه را دوباره انجام دهید.',
  ),
  noKey(
    'no_key',
    'کلید Gemini ثبت نشده',
    'روی سرور هنوز هیچ کلید Gemini ذخیره نشده است.',
    'از تنظیمات ← راه‌اندازی اولیه، کد راه‌اندازی و کلید Gemini را وارد کنید.',
  ),
  invalidKey(
    'invalid_key',
    'کلید Gemini نامعتبر است',
    'گوگل کلید API را رد کرد (نامعتبر یا غیرفعال).',
    'در Google AI Studio یک کلید تازه بسازید و از تنظیمات آن را جایگزین کنید.',
  ),
  quotaExhausted(
    'quota_exhausted',
    'سهمیه‌ی روزانه تمام شد',
    'سهمیه‌ی رایگان امروزِ همه‌ی مدل‌ها مصرف شده است (خطای ۴۲۹).',
    'سهمیه نیمه‌شب به وقت آمریکا (حدود ۱۱:۳۰ صبح تهران؛ تابستان ۱۰:۳۰) تازه می‌شود. تا آن زمان ترجمه‌ها در صف می‌مانند.',
  ),
  modelOverloaded(
    'model_overloaded',
    'سرورهای گوگل شلوغ است',
    'مدل‌ها موقتاً پاسخ نمی‌دهند (خطای ۵۰۳).',
    'چند دقیقه بعد دوباره امتحان کنید؛ برنامه خودش هم دوباره تلاش می‌کند.',
  ),
  regionBlocked(
    'region_blocked',
    'منطقه پشتیبانی نمی‌شود',
    'گوگل درخواست را به‌دلیل منطقه‌ی جغرافیایی سرور رد کرد.',
    'این مشکل سمت سرور است، نه فیلترشکن شما. منطقه‌ی اجرای Worker را تغییر دهید یا بعداً امتحان کنید.',
  ),
  safetyBlock(
    'safety_block',
    'مسدود به‌دلیل فیلتر ایمنی',
    'با وجود غیرفعال‌بودن فیلترها، مدل این متن را مسدود کرد.',
    'برنامه مدل‌های دیگر را هم امتحان کرد. می‌توانید متن را به بخش‌های کوچک‌تر تقسیم کنید.',
  ),
  timeout(
    'timeout',
    'زمان پاسخ تمام شد',
    'پاسخ در زمان مقرر نرسید (متن طولانی یا شبکه‌ی کند).',
    'دوباره امتحان کنید یا متن را کوتاه‌تر کنید. اتصال فیلترشکن را هم بررسی کنید.',
  ),
  badOutput(
    'bad_output',
    'خروجی نامعتبر',
    'پاسخ مدل خالی یا ناقص بود و قابل استفاده نبود.',
    'دوباره امتحان کنید؛ معمولاً تلاش دوم درست می‌شود.',
  ),
  upstreamUnreachable(
    'upstream_unreachable',
    'سرور به گوگل دسترسی ندارد',
    'سرور شما بالا است اما به Gemini وصل نمی‌شود.',
    'مشکل از سمت شما نیست. چند دقیقه بعد دوباره امتحان کنید.',
  ),
  badRequest(
    'bad_request',
    'درخواست نامعتبر',
    'سرور درخواست را نپذیرفت (مثلاً متن خالی یا بیش از حد طولانی).',
    'متن را بررسی کنید و دوباره بفرستید.',
  ),
  serverOutdated(
    'server_outdated',
    'سرور قدیمی است و باید به‌روز شود',
    'نسخه‌ی سرور (Cloudflare Worker) قدیمی‌تر از برنامه است و این قابلیت را هنوز ندارد (مثلاً «مکالمه» یا «تمرین جمله‌ی خودم»). مشکل از درخواست شما یا اینترنت نیست.',
    'سرور را به آخرین نسخه به‌روز (دوباره deploy) کنید؛ بعد از به‌روزرسانی همین صفحه بدون تغییر دیگری کار می‌کند. وضعیت نسخه در «گزارش‌ها» دیده می‌شود.',
  ),
  notConfigured(
    'not_configured',
    'نشانی سرور تنظیم نشده',
    'هنوز نشانی سرور در تنظیمات وارد نشده است.',
    'به تنظیمات بروید و نشانی سرور (https://…workers.dev) را وارد کنید.',
  ),
  cancelled('cancelled', 'لغو شد', 'درخواست لغو شد.', ''),
  unknown('unknown', 'خطای ناشناخته', 'خطای پیش‌بینی‌نشده‌ای رخ داد.', 'دوباره امتحان کنید. جزئیات در گزارش‌ها ثبت شده است.');

  const ApiErrorKind(this.code, this._titleFa, this._reasonFa, this._fixFa);
  final String code;
  final String _titleFa;
  final String _reasonFa;
  final String _fixFa;

  /// Texts in the side's language (Persian, or plain Japanese on the Japanese-speaker side).
  String get titleFa => loc(_titleFa);
  String get reasonFa => loc(_reasonFa);
  String get fixFa => loc(_fixFa);

  static ApiErrorKind fromCode(String? code) {
    if (code == null) return ApiErrorKind.unknown;
    for (final k in ApiErrorKind.values) {
      if (k.code == code) return k;
    }
    return ApiErrorKind.unknown;
  }

  /// Network-level problems: the request should go into the offline queue.
  bool get isNetwork => this == offline || this == serverUnreachable || this == timeout;

  /// Worth an automatic retry with backoff.
  bool get isTransient =>
      this == serverUnreachable || this == timeout || this == modelOverloaded || this == upstreamUnreachable || this == badOutput;
}

class ApiException implements Exception {
  ApiException(this.kind, {this.httpStatus, this.messageFa, this.fixFa, this.messageRaw, this.endpoint, this.resetAt});
  final ApiErrorKind kind;

  /// When the server says today's free quota of every online model comes back (quota_exhausted, reset_at).
  final DateTime? resetAt;
  final int? httpStatus;
  final String? messageFa;
  final String? fixFa;
  final String? messageRaw;
  final String? endpoint;

  /// The server writes its messages in Persian; the Japanese-speaker side shows the kind's own Japanese text.
  String get displayFa => (!isJaSide && messageFa != null && messageFa!.trim().isNotEmpty) ? messageFa! : kind.reasonFa;
  /// One line for an inline error: «عنوان: توضیح».
  String get summaryFa => '${kind.titleFa}: $displayFa';

  String get displayFixFa => (!isJaSide && fixFa != null && fixFa!.trim().isNotEmpty) ? fixFa! : kind.fixFa;

  @override
  String toString() => 'ApiException(${kind.code}, http=$httpStatus, $messageRaw)';
}

/// Pure classification of a Dio failure into an [ApiErrorKind].
/// [deviceOnline] is the connectivity layer's view of whether any network interface is up.
ApiException classifyDioError(DioException e, {required bool deviceOnline}) {
  final endpoint = e.requestOptions.path;
  final inner = e.error;
  final raw = _short('${e.type.name}: ${inner ?? e.message ?? ''}');

  switch (e.type) {
    case DioExceptionType.cancel:
      return ApiException(ApiErrorKind.cancelled, endpoint: endpoint, messageRaw: raw);
    case DioExceptionType.connectionTimeout:
      return ApiException(
        deviceOnline ? ApiErrorKind.serverUnreachable : ApiErrorKind.offline,
        endpoint: endpoint,
        messageRaw: raw,
      );
    case DioExceptionType.sendTimeout:
    case DioExceptionType.receiveTimeout:
    case DioExceptionType.transformTimeout:
      return ApiException(deviceOnline ? ApiErrorKind.timeout : ApiErrorKind.offline, endpoint: endpoint, messageRaw: raw);
    case DioExceptionType.badCertificate:
      return ApiException(ApiErrorKind.serverUnreachable, endpoint: endpoint, messageRaw: raw);
    case DioExceptionType.connectionError:
      return ApiException(
        deviceOnline ? ApiErrorKind.serverUnreachable : ApiErrorKind.offline,
        endpoint: endpoint,
        messageRaw: raw,
      );
    case DioExceptionType.badResponse:
      return classifyResponse(e.response?.statusCode, e.response?.data, endpoint: endpoint);
    case DioExceptionType.unknown:
      if (inner is SocketException || inner is HandshakeException || inner is TlsException || inner is HttpException) {
        return ApiException(
          deviceOnline ? ApiErrorKind.serverUnreachable : ApiErrorKind.offline,
          endpoint: endpoint,
          messageRaw: raw,
        );
      }
      if (inner is FormatException) {
        // A non-JSON body (e.g. an HTML page injected by a filter) where our JSON API should answer.
        return ApiException(ApiErrorKind.serverUnreachable, endpoint: endpoint, messageRaw: raw);
      }
      return ApiException(deviceOnline ? ApiErrorKind.unknown : ApiErrorKind.offline, endpoint: endpoint, messageRaw: raw);
  }
}

/// Classifies an HTTP error response. Prefers the backend's own `kind`.
ApiException classifyResponse(int? status, dynamic data, {String? endpoint}) {
  String? kindCode;
  String? messageFa;
  String? fixFa;
  String? messageRaw;
  DateTime? resetAt;
  if (data is Map) {
    final err = data['error'];
    if (err is Map) {
      final ra = err['reset_at'];
      if (ra is num && ra > 0) resetAt = DateTime.fromMillisecondsSinceEpoch(ra.toInt(), isUtc: true);
      kindCode = err['kind']?.toString();
      messageFa = err['message_fa']?.toString();
      fixFa = err['fix_fa']?.toString();
      messageRaw = err['message_raw']?.toString() ?? err['message']?.toString();
    } else if (err is String) {
      kindCode = err;
    }
    kindCode ??= data['kind']?.toString();
    messageFa ??= data['message_fa']?.toString();
    messageRaw ??= data['message']?.toString();
  }
  // An unknown route: the app is newer than the deployed Worker (old Workers answer 404 bad_request
  // «چنین مسیری وجود ندارد», new ones 404 not_found). Never shown as «درخواست نامعتبر».
  if (status == 404 && !(data is String && _looksLikeHtml(data)) && (kindCode == null || kindCode == 'bad_request' || kindCode == 'not_found')) {
    return ApiException(ApiErrorKind.serverOutdated, httpStatus: status, messageRaw: messageRaw ?? 'HTTP 404 (route missing)', endpoint: endpoint);
  }
  if (kindCode == 'not_found') {
    return ApiException(ApiErrorKind.serverOutdated, httpStatus: status, messageRaw: messageRaw, endpoint: endpoint);
  }
  if (kindCode != null) {
    final k = ApiErrorKind.fromCode(kindCode);
    if (k != ApiErrorKind.unknown || kindCode == 'unknown') {
      return ApiException(k, httpStatus: status, messageFa: messageFa, fixFa: fixFa, messageRaw: messageRaw, endpoint: endpoint, resetAt: resetAt);
    }
  }
  // No structured body from our Worker.
  final isJson = data is Map || data is List;
  if (!isJson && data is String && _looksLikeHtml(data)) {
    // HTML where JSON is expected: a captive portal / filtering page answered instead of our server.
    return ApiException(
      ApiErrorKind.serverUnreachable,
      httpStatus: status,
      messageRaw: 'non-JSON (HTML) response',
      endpoint: endpoint,
    );
  }
  final ApiErrorKind k;
  switch (status) {
    case 400:
    case 413:
      k = ApiErrorKind.badRequest;
    case 401:
    case 403:
      k = ApiErrorKind.unauthorized;
    case 408:
    case 504:
      k = ApiErrorKind.timeout;
    case 429:
      k = ApiErrorKind.quotaExhausted;
    case 502:
      k = ApiErrorKind.upstreamUnreachable;
    case 503:
      k = ApiErrorKind.modelOverloaded;
    case 520:
    case 521:
    case 522:
    case 523:
    case 524:
    case 525:
    case 526:
      k = ApiErrorKind.serverUnreachable; // Cloudflare edge errors
    default:
      k = ApiErrorKind.unknown;
  }
  return ApiException(k, httpStatus: status, messageFa: messageFa, messageRaw: messageRaw ?? 'HTTP $status', endpoint: endpoint);
}

bool _looksLikeHtml(String s) {
  final t = s.trimLeft().toLowerCase();
  return t.startsWith('<!doctype') || t.startsWith('<html') || t.contains('<body');
}

String _short(String s) => s.length > 300 ? '${s.substring(0, 300)}…' : s;
