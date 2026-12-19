// Data models mirroring the Worker API contract in ARCHITECTURE.md.
// Parsing is lenient: missing fields become null/empty instead of throwing.

import 'dart:convert';

List<String> _strList(dynamic v) => v is List ? v.where((e) => e != null).map((e) => e.toString()).toList() : const [];
String? _str(dynamic v) => v?.toString();
int? _int(dynamic v) => v is int ? v : (v is num ? v.toInt() : int.tryParse('${v ?? ''}'));
double? _dbl(dynamic v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
Map<String, dynamic> _map(dynamic v) => v is Map ? v.cast<String, dynamic>() : <String, dynamic>{};
List<Map<String, dynamic>> _maps(dynamic v) =>
    v is List ? v.whereType<Map>().map((m) => m.cast<String, dynamic>()).toList() : const [];

enum TranslateDirection {
  auto('auto', 'تشخیص خودکار'),
  jaFa('ja-fa', 'ژاپنی ← فارسی'),
  faJa('fa-ja', 'فارسی ← ژاپنی');

  const TranslateDirection(this.code, this.labelFa);
  final String code;
  final String labelFa;

  static TranslateDirection fromCode(String? c) =>
      TranslateDirection.values.firstWhere((d) => d.code == c, orElse: () => TranslateDirection.auto);
}

class TranslateRequest {
  TranslateRequest({
    required this.text,
    this.direction = TranslateDirection.auto,
    this.mode = 'standard',
    this.register,
    this.wantLiteral = false,
  });

  final String text;
  final TranslateDirection direction;
  final String mode; // standard | manga
  final String? register; // formal | casual (fa-ja)
  final bool wantLiteral;

  Map<String, dynamic> toJson() => {
    'text': text,
    'direction': direction.code,
    'mode': mode,
    if (register != null) 'register': register,
    'want_literal': wantLiteral,
  };

  factory TranslateRequest.fromJson(Map<String, dynamic> j) => TranslateRequest(
    text: _str(j['text']) ?? '',
    direction: TranslateDirection.fromCode(_str(j['direction'])),
    mode: _str(j['mode']) ?? 'standard',
    register: _str(j['register']),
    wantLiteral: j['want_literal'] == true,
  );

  /// Long texts need a long receive timeout.
  bool get isLong => text.length > 1500;
}

class TranslationChunk {
  TranslationChunk({
    required this.index,
    required this.source,
    this.translationNatural,
    this.translationLiteral,
    this.notesFa = const [],
  });
  final int index;
  final String source;
  final String? translationNatural; // null => this chunk failed (never silently dropped)
  final String? translationLiteral;
  final List<String> notesFa;

  factory TranslationChunk.fromJson(Map<String, dynamic> j) => TranslationChunk(
    index: _int(j['index']) ?? 0,
    source: _str(j['source']) ?? '',
    translationNatural: _str(j['translation_natural']),
    translationLiteral: _str(j['translation_literal']),
    notesFa: _strList(j['notes_fa']),
  );
}

class UncertaintyItem {
  UncertaintyItem({required this.span, this.possibleMeaningsFa = const [], this.chosen, this.reasonFa});
  final String span;
  final List<String> possibleMeaningsFa;
  final String? chosen;
  final String? reasonFa;
  factory UncertaintyItem.fromJson(Map<String, dynamic> j) => UncertaintyItem(
    span: _str(j['span']) ?? '',
    possibleMeaningsFa: _strList(j['possible_meanings_fa']),
    chosen: _str(j['chosen']),
    reasonFa: _str(j['reason_fa']),
  );
}

class QaReport {
  QaReport({this.allChunksReturned = true, this.lengthRatio, this.warningsFa = const []});
  final bool allChunksReturned;
  final double? lengthRatio;
  final List<String> warningsFa;
  factory QaReport.fromJson(Map<String, dynamic> j) => QaReport(
    allChunksReturned: j['all_chunks_returned'] != false,
    lengthRatio: _dbl(j['length_ratio']),
    warningsFa: _strList(j['warnings_fa']),
  );
}

class TranslationResult {
  TranslationResult({
    required this.raw,
    this.requestId,
    this.detected,
    required this.direction,
    required this.sourceText,
    this.chunks = const [],
    this.translationNatural,
    this.translationLiteral,
    this.japaneseText,
    this.uncertainty = const [],
    QaReport? qa,
    this.providerId,
    this.providerModel,
    this.cached = false,
  }) : qa = qa ?? QaReport();

  final Map<String, dynamic> raw;
  final String? requestId;
  final String? detected; // ja | fa
  final String direction;
  final String sourceText;
  final List<TranslationChunk> chunks;
  final String? translationNatural;
  final String? translationLiteral;
  final String? japaneseText;
  final List<UncertaintyItem> uncertainty;
  final QaReport qa;
  final String? providerId;
  final String? providerModel;
  final bool cached;

  factory TranslationResult.fromJson(Map<String, dynamic> j) {
    final p = _map(j['provider']);
    return TranslationResult(
      raw: j,
      requestId: _str(j['request_id']),
      detected: _str(j['detected']),
      direction: _str(j['direction']) ?? 'auto',
      sourceText: _str(j['source_text']) ?? '',
      chunks: _maps(j['chunks']).map(TranslationChunk.fromJson).toList()..sort((a, b) => a.index.compareTo(b.index)),
      translationNatural: _str(j['translation_natural']),
      translationLiteral: _str(j['translation_literal']),
      japaneseText: _str(j['japanese_text']),
      uncertainty: _maps(j['uncertainty']).map(UncertaintyItem.fromJson).toList(),
      qa: QaReport.fromJson(_map(j['qa'])),
      providerId: _str(p['id']),
      providerModel: _str(p['model']),
      cached: j['cached'] == true,
    );
  }

  String encode() => jsonEncode(raw);
  static TranslationResult decode(String s) => TranslationResult.fromJson(_map(jsonDecode(s)));

  bool get isFaToJa => direction == 'fa-ja' || (direction == 'auto' && detected == 'fa');

  /// The Japanese side of the pair (source for ja→fa, generated text for fa→ja).
  String get japanese => (japaneseText != null && japaneseText!.trim().isNotEmpty) ? japaneseText! : (isFaToJa ? '' : sourceText);

  /// The Persian side of the pair.
  String get persian => isFaToJa ? sourceText : (translationNatural ?? '');

  int get failedChunks => chunks.where((c) => c.translationNatural == null || c.translationNatural!.trim().isEmpty).length;

  List<String> get allNotes => [for (final c in chunks) ...c.notesFa];
}

class WordAnalysis {
  WordAnalysis({
    required this.surface,
    this.lemma,
    this.readingKana,
    this.romaji,
    this.meaningFa,
    this.grammarRoleFa,
    this.formationFa,
    this.usageFa,
    this.formality,
  });
  final String surface;
  final String? lemma, readingKana, romaji, meaningFa, grammarRoleFa, formationFa, usageFa, formality;
  factory WordAnalysis.fromJson(Map<String, dynamic> j) => WordAnalysis(
    surface: _str(j['surface']) ?? '',
    lemma: _str(j['lemma']),
    readingKana: _str(j['reading_kana']),
    romaji: _str(j['romaji']),
    meaningFa: _str(j['meaning_fa']),
    grammarRoleFa: _str(j['grammar_role_fa']),
    formationFa: _str(j['formation_fa']),
    usageFa: _str(j['usage_fa']),
    formality: _str(j['formality']),
  );
}

class AlternativeExpression {
  AlternativeExpression({
    required this.style,
    required this.japanese,
    this.romaji,
    this.persian,
    this.differenceFa,
    this.frequency,
  });
  final String style, japanese;
  final String? romaji, persian, differenceFa, frequency;
  factory AlternativeExpression.fromJson(Map<String, dynamic> j) => AlternativeExpression(
    style: _str(j['style']) ?? 'natural',
    japanese: _str(j['japanese']) ?? '',
    romaji: _str(j['romaji']),
    persian: _str(j['persian']),
    differenceFa: _str(j['difference_fa']),
    frequency: _str(j['frequency']),
  );

  static const styleFa = {
    'formal': 'رسمی',
    'casual': 'خودمانی',
    'polite': 'مؤدبانه',
    'very_casual': 'خیلی خودمانی',
    'literary': 'ادبی',
    'romantic': 'عاشقانه',
    'internet': 'اینترنتی',
    'youth_slang': 'عامیانه‌ی جوانان',
    'dramatic': 'دراماتیک',
    'natural': 'طبیعی (بومی)',
  };
  static const frequencyFa = {'very_common': 'بسیار رایج', 'common': 'رایج', 'rare': 'کم‌کاربرد'};
  String get styleLabel => styleFa[style] ?? style;
  String get frequencyLabel => frequencyFa[frequency] ?? (frequency ?? '');
}

class AnalysisResult {
  AnalysisResult({
    required this.raw,
    this.words = const [],
    this.alternatives = const [],
    this.mostNaturalStyle,
    this.honorificsFa = const [],
    this.uncertaintyFa = const [],
  });
  final Map<String, dynamic> raw;
  final List<WordAnalysis> words;
  final List<AlternativeExpression> alternatives;
  final String? mostNaturalStyle;
  final List<String> honorificsFa;
  final List<String> uncertaintyFa;
  factory AnalysisResult.fromJson(Map<String, dynamic> j) => AnalysisResult(
    raw: j,
    words: _maps(j['words']).map(WordAnalysis.fromJson).toList(),
    alternatives: _maps(j['alternatives']).map(AlternativeExpression.fromJson).toList(),
    mostNaturalStyle: _str(j['most_natural_style']),
    honorificsFa: _strList(j['honorifics_fa']),
    uncertaintyFa: _strList(j['uncertainty_fa']),
  );
  String encode() => jsonEncode(raw);
  static AnalysisResult decode(String s) => AnalysisResult.fromJson(_map(jsonDecode(s)));
}

class PingResult {
  PingResult({required this.ok, this.version, this.time, this.latencyMs});
  final bool ok;
  final String? version;
  final String? time;
  final int? latencyMs;
}

class QuotaInfo {
  QuotaInfo({this.usedToday = 0, this.estLimit});
  final int usedToday;
  final int? estLimit;
  factory QuotaInfo.fromJson(Map<String, dynamic> j) =>
      QuotaInfo(usedToday: _int(j['used_today']) ?? 0, estLimit: _int(j['est_limit']));
}

class ErrorInfo {
  ErrorInfo({required this.kind, this.httpStatus, this.messageFa, this.messageRaw});
  final String kind;
  final int? httpStatus;
  final String? messageFa, messageRaw;
  factory ErrorInfo.fromJson(Map<String, dynamic> j) => ErrorInfo(
    kind: _str(j['kind']) ?? 'unknown',
    httpStatus: _int(j['http_status']),
    messageFa: _str(j['message_fa']),
    messageRaw: _str(j['message_raw']),
  );
}

class ProviderStatus {
  ProviderStatus({required this.id, required this.model, required this.ok, this.latencyMs, this.error, QuotaInfo? quota})
    : quota = quota ?? QuotaInfo();
  final String id, model;
  final bool ok;
  final int? latencyMs;
  final ErrorInfo? error;
  final QuotaInfo quota;
  factory ProviderStatus.fromJson(Map<String, dynamic> j) => ProviderStatus(
    id: _str(j['id']) ?? '',
    model: _str(j['model']) ?? _str(j['id']) ?? '',
    ok: _str(j['status']) == 'ok',
    latencyMs: _int(j['latency_ms']),
    error: j['error'] is Map ? ErrorInfo.fromJson(_map(j['error'])) : null,
    quota: QuotaInfo.fromJson(_map(j['quota'])),
  );
}

/// A classified error with a timestamp (from the server's last_errors or the local log).
class ErrorEvent {
  ErrorEvent({
    required this.kind,
    required this.time,
    this.source = 'server',
    this.model,
    this.httpStatus,
    this.message,
    this.endpoint,
  });
  final String kind;
  final DateTime time;
  final String source; // server | app
  final String? model;
  final int? httpStatus;
  final String? message;
  final String? endpoint;

  factory ErrorEvent.fromServer(Map<String, dynamic> j) {
    final t = _str(j['time']) ?? _str(j['at']) ?? _str(j['ts']);
    DateTime time;
    final asInt = _int(t);
    if (asInt != null && t != null && !t.contains('-')) {
      time = DateTime.fromMillisecondsSinceEpoch(asInt > 100000000000 ? asInt : asInt * 1000);
    } else {
      time = DateTime.tryParse(t ?? '')?.toLocal() ?? DateTime.now();
    }
    return ErrorEvent(
      kind: _str(j['kind']) ?? 'unknown',
      time: time,
      source: 'server',
      model: _str(j['model']),
      httpStatus: _int(j['http_status']),
      message: _str(j['message_fa']) ?? _str(j['message']),
    );
  }
}

class HealthReport {
  HealthReport({required this.overall, this.checkedAt, this.providers = const [], this.lastErrors = const []});
  final String overall; // ok | degraded | down
  final DateTime? checkedAt;
  final List<ProviderStatus> providers;
  final List<ErrorEvent> lastErrors;
  factory HealthReport.fromJson(Map<String, dynamic> j) => HealthReport(
    overall: _str(j['overall']) ?? 'down',
    checkedAt: DateTime.tryParse(_str(j['checked_at']) ?? '')?.toLocal(),
    providers: _maps(j['providers']).map(ProviderStatus.fromJson).toList(),
    lastErrors: _maps(j['last_errors']).map(ErrorEvent.fromServer).toList(),
  );
}
