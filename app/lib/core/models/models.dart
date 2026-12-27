// Data models mirroring the Worker API contract in ARCHITECTURE.md.
// Parsing is lenient: missing fields become null/empty instead of throwing.

import 'dart:convert';
import '../mode/app_side.dart';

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
    this.model,
  });
  final int index;
  final String source;
  final String? translationNatural; // null => this chunk failed (never silently dropped)
  final String? translationLiteral;
  final List<String> notesFa;

  /// Model id that produced this chunk (null for a failed chunk).
  final String? model;

  factory TranslationChunk.fromJson(Map<String, dynamic> j) => TranslationChunk(
    index: _int(j['index']) ?? 0,
    source: _str(j['source']) ?? '',
    translationNatural: _str(j['translation_natural']),
    translationLiteral: _str(j['translation_literal']),
    notesFa: _strList(j['notes_fa']),
    model: _str(j['model']),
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
    this.providerLabelFa,
    this.providersUsed = const {},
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
  final String? providerLabelFa;

  /// Model id → number of chunks it translated.
  final Map<String, int> providersUsed;
  final bool cached;

  /// Short label(s) of the model(s) that made this translation, e.g. «3.1 Flash-Lite» or «3.1 Flash-Lite ×۲، Gemma 4 31B ×۱».
  String? get modelsLabelFa {
    if (providersUsed.length > 1) {
      final e = providersUsed.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
      return e.map((x) => '${modelLabelFa(x.key)} ×${_faDigits(x.value)}').join('، ');
    }
    if (providerLabelFa != null && providerLabelFa!.isNotEmpty) return providerLabelFa;
    if (providerModel != null) return modelLabelFa(providerModel!);
    return null;
  }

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
      providerLabelFa: _str(p['label_fa']),
      providersUsed: {
        for (final e in _map(j['providers_used']).entries)
          if (_int(e.value) != null) e.key: _int(e.value)!,
      },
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
  static const styleJa = {
    'formal': 'ていねい',
    'casual': 'くだけた',
    'polite': '丁寧語《ていねいご》',
    'very_casual': 'とてもくだけた',
    'literary': '文学的',
    'romantic': '恋人《こいびと》向け',
    'internet': 'ネット',
    'youth_slang': '若者ことば',
    'dramatic': 'ドラマ風',
    'natural': '自然（ネイティブ）',
  };
  static const frequencyJa = {'very_common': 'とてもよく使う', 'common': 'よく使う', 'rare': 'あまり使わない'};
  String get styleLabel => isJaSide ? plainRuby(styleJa[style] ?? style) : (styleFa[style] ?? style);
  String get frequencyLabel => isJaSide ? (frequencyJa[frequency] ?? (frequency ?? '')) : (frequencyFa[frequency] ?? (frequency ?? ''));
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
  QuotaInfo({this.usedToday = 0, this.estLimit, this.translationsToday = 0});
  final int usedToday;
  final int? estLimit;
  final int translationsToday;
  factory QuotaInfo.fromJson(Map<String, dynamic> j) => QuotaInfo(
    usedToday: _int(j['used_today']) ?? 0,
    estLimit: _int(j['est_limit']),
    translationsToday: _int(j['translations_today']) ?? 0,
  );

  /// «۱۲/۲۰» (or just «۱۲» when the limit is unknown).
  String get usageFa => estLimit != null ? '${_faDigits(usedToday)}/${_faDigits(estLimit!)}' : _faDigits(usedToday);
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
  ProviderStatus({
    required this.id,
    required this.model,
    required this.ok,
    this.latencyMs,
    this.error,
    QuotaInfo? quota,
    String? labelFa,
    this.scarce = false,
    this.probed = true,
  }) : quota = quota ?? QuotaInfo(),
       labelFa = labelFa ?? modelLabelFa(id.isNotEmpty ? id : model);
  final String id, model;
  final String labelFa;

  /// Low daily quota (≈20/day): the server never probes it live.
  final bool scarce;
  final bool probed;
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
    labelFa: _str(j['label_fa']),
    scarce: j['scarce'] == true,
    probed: j['probed'] != false,
  );
}

/// One model the server's router knows (GET /v1/router → catalog).
class RouterModelInfo {
  RouterModelInfo({required this.id, required this.labelFa, this.estLimit, this.rpm, this.scarce = false});
  final String id;
  final String labelFa;
  final int? estLimit;
  final int? rpm;
  final bool scarce;
  factory RouterModelInfo.fromJson(Map<String, dynamic> j) {
    final id = _str(j['id']) ?? '';
    return RouterModelInfo(
      id: id,
      labelFa: _str(j['label_fa']) ?? modelLabelFa(id),
      estLimit: _int(j['est_limit']),
      rpm: _int(j['rpm']),
      scarce: j['scarce'] == true,
    );
  }
}

/// Server-side model order (KV cfg:router).
class ModelRouterConfig {
  ModelRouterConfig({required this.order, this.defaultOrder = const [], this.custom = false, this.catalog = const []});
  final List<String> order;
  final List<String> defaultOrder;
  final bool custom;
  final List<RouterModelInfo> catalog;
  factory ModelRouterConfig.fromJson(Map<String, dynamic> j) => ModelRouterConfig(
    order: _strList(j['order']),
    defaultOrder: _strList(j['default_order']),
    custom: j['custom'] == true,
    catalog: _maps(j['catalog']).map(RouterModelInfo.fromJson).toList(),
  );

  RouterModelInfo? info(String id) {
    for (final m in catalog) {
      if (m.id == id) return m;
    }
    return null;
  }
}

/// Short, readable name for a model id (the server also sends label_fa; this is the fallback).
String modelLabelFa(String id) {
  const known = {
    'gemini-4-hydrogen': 'Hydrogen',
    'gemini-3.8-flash': '3.8 Flash',
    'gemini-3.1-flash-lite': '3.1 Flash-Lite',
    'gemini-3.5-flash-lite': '3.5 Flash-Lite',
    'gemma-4-31b-it': 'Gemma 4 31B',
    'gemma-4-26b-a4b-it': 'Gemma 4 26B',
  };
  return known[id] ?? id;
}

String _faDigits(int n) {
  if (isJaSide) return '$n';
  const fa = '۰۱۲۳۴۵۶۷۸۹';
  return n.toString().split('').map((c) {
    final d = int.tryParse(c);
    return d == null ? c : fa[d];
  }).join();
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
  HealthReport({required this.overall, this.checkedAt, this.providers = const [], this.lastErrors = const [], this.voice = const {}});
  final String overall; // ok | degraded | down

  /// Server side of Reports → صدا: online TTS engines, tts/converse requests, speech-input sources today.
  final Map<String, dynamic> voice;
  final DateTime? checkedAt;
  final List<ProviderStatus> providers;
  final List<ErrorEvent> lastErrors;
  factory HealthReport.fromJson(Map<String, dynamic> j) => HealthReport(
    overall: _str(j['overall']) ?? 'down',
    checkedAt: DateTime.tryParse(_str(j['checked_at']) ?? '')?.toLocal(),
    providers: _maps(j['providers']).map(ProviderStatus.fromJson).toList(),
    lastErrors: _maps(j['last_errors']).map(ErrorEvent.fromServer).toList(),
    voice: j['voice'] is Map ? (j['voice'] as Map).cast<String, dynamic>() : const {},
  );
}
