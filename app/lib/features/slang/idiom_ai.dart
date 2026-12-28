// «معنی با هوش مصنوعی» / 「AIで意味を見る」: a labelled AI explanation of a proverb / کنایه / slang entry
// (POST /v1/explain_idiom, Gemini text model). The packs keep only meanings taken from a recorded source; this is the
// extra, clearly marked layer: plain meaning, usage, when to say it, one example, and the closest equivalent in the
// other language only when the model is confident (otherwise it says there is none). Never stored in the pack; the
// server caches answers for 90 days and the app keeps the answers of this session in memory.
import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_errors.dart';
import '../../core/off_main.dart';
import '../../core/services.dart';
import '../../core/widgets/bidi_text.dart';
import '../../core/widgets/ja_text.dart';
import 'slang_model.dart';

/// One AI answer (see backend/src/explain_idiom.ts).
class IdiomAiResult {
  IdiomAiResult(this.j);
  final Map<String, dynamic> j;
  String _s(String k) => (j[k] as String? ?? '').trim();
  String get meaning => _s('meaning');
  String get usage => _s('usage');
  String get when => _s('when');
  bool get refused => j['refused'] == 'slur';
  String get label => _s('label');
  bool get cached => j['cached'] == true;
  String get exampleText => ((j['example'] as Map?)?['text'] as String? ?? '').trim();
  String get exampleTranslation => ((j['example'] as Map?)?['translation'] as String? ?? '').trim();
  String get equivalent => ((j['equivalent'] as Map?)?['text'] as String? ?? '').trim();
  String get equivalentReading => ((j['equivalent'] as Map?)?['reading'] as String? ?? '').trim();
}

/// Fixed labels (the server sends the same; shown even when an answer lacks them).
const kIdiomAiLabelFa = 'توضیح هوش مصنوعی — ممکن است اشتباه باشد';
const kIdiomAiLabelJa = 'AIによる説明（まちがいの可能性あり）';

class IdiomAiService {
  IdiomAiService._();
  static final IdiomAiService I = IdiomAiService._();

  /// Tests and screenshots: a fake API (never the network).
  IdiomApi? apiOverride;
  IdiomApi? get _api {
    if (apiOverride != null) return apiOverride;
    if (!AppServices.isReady) return null;
    final a = AppServices.I.api;
    return a is IdiomApi ? a as IdiomApi : null;
  }

  final Map<String, IdiomAiResult> _memo = {};
  final SingleFlight<String, IdiomAiResult> _flight = SingleFlight();

  static Map<String, dynamic> bodyFor(SlangEntry e, {required String target}) => {
    'idiom': e.word,
    'lang': e.lang,
    'target': target,
    'section': e.section,
    if (e.reading.isNotEmpty && e.reading != e.word) 'reading': e.reading,
    if (e.faMeaning.isNotEmpty) 'source_meaning': e.faMeaning else if (e.lang == 'ja' && e.meaning.isNotEmpty) 'source_meaning': e.meaning,
  };

  IdiomAiResult? cached(SlangEntry e, String target) => _memo['${e.id}|$target'];

  /// Tests: forget this session's answers.
  void debugClear() => _memo.clear();

  Future<IdiomAiResult> explain(SlangEntry e, {required String target}) {
    final key = '${e.id}|$target';
    final hit = _memo[key];
    if (hit != null) return Future.value(hit);
    return _flight(key, () async {
      final api = _api;
      if (api == null) throw ApiException(ApiErrorKind.serverUnreachable, endpoint: '/v1/explain_idiom');
      final r = IdiomAiResult(await api.explainIdiom(bodyFor(e, target: target)));
      if (r.meaning.isEmpty && !r.refused) throw ApiException(ApiErrorKind.badOutput, endpoint: '/v1/explain_idiom', messageRaw: 'empty');
      _memo[key] = r;
      return r;
    });
  }
}

/// The AI button and its answer, inside an entry's detail. [persianUi] = Persian-speaker side (explanation in Persian).
class IdiomAiBox extends StatefulWidget {
  const IdiomAiBox({super.key, required this.entry, required this.persianUi, this.service});
  final SlangEntry entry;
  final bool persianUi;
  final IdiomAiService? service;
  @override
  State<IdiomAiBox> createState() => _IdiomAiBoxState();
}

class _IdiomAiBoxState extends State<IdiomAiBox> {
  late final IdiomAiService _svc = widget.service ?? IdiomAiService.I;
  IdiomAiResult? _r;
  bool _busy = false;
  String? _error;

  String get _target => widget.persianUi ? 'fa' : 'ja';

  @override
  void initState() {
    super.initState();
    _r = _svc.cached(widget.entry, _target);
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await _svc.explain(widget.entry, target: _target);
      if (mounted) setState(() => _r = r);
    } catch (e) {
      if (!mounted) return;
      final offline = e is ApiException && (e.kind == ApiErrorKind.offline || e.kind == ApiErrorKind.serverUnreachable);
      setState(() => _error = widget.persianUi
          ? (offline
              ? 'الان به سرور وصل نیستیم. توضیح هوش مصنوعی فقط با اینترنت کار می‌کند؛ معنی‌های منبع‌دار بالا آفلاین هم هستند.'
              : 'توضیح هوش مصنوعی الان آماده نشد (شاید سهمیه‌ی امروز تمام شده). کمی بعد دوباره بزنید.')
          : (offline
              ? 'いまサーバーにつながりません。AIの説明はインターネットが必要です（出典の意味はオフラインでも見られます）。'
              : 'AIの説明をいま作れませんでした（今日の回数が終わったのかもしれません）。少しあとでもう一度押してください。'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fa = widget.persianUi;
    final e = widget.entry;
    final more = e.hasSourcedMeaning;
    final r = _r;
    final btnLabel = fa ? (more ? 'توضیح بیشتر با هوش مصنوعی' : 'معنی با هوش مصنوعی') : (more ? 'AIでくわしく見る' : 'AIで意味を見る');
    Widget txt(String t, {double size = 14.5, FontWeight? w, Color? c}) => fa
        ? BidiText(t, style: TextStyle(fontSize: size, height: 1.6, fontWeight: w, color: c ?? CN.text))
        : Text(t, style: JaText.style(size: size, weight: w ?? FontWeight.w400, color: c ?? CN.text).copyWith(height: 1.55));
    Widget src(String t, {double size = 15}) => e.lang == 'fa'
        ? Text(t, textDirection: TextDirection.rtl, style: TextStyle(fontSize: size, height: 1.6, color: CN.text, fontWeight: FontWeight.w600))
        : Text(t, style: JaText.style(size: size, weight: FontWeight.w600, color: CN.text));
    Widget part(String title, String body) => body.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              txt(title, size: 12, w: FontWeight.w800, c: CN.accentText),
              const SizedBox(height: 2),
              txt(body),
            ]),
          );
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (r == null)
          OutlinedButton.icon(
            key: const Key('idiom-ai-button'),
            onPressed: _busy ? null : _load,
            icon: _busy
                ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: CN.accentText))
                : Icon(Icons.auto_awesome_rounded, size: 18, color: CN.accentText),
            label: Text(btnLabel, style: fa ? const TextStyle(fontWeight: FontWeight.w700) : JaText.style(size: 14, weight: FontWeight.w700, color: CN.text)),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Container(
              key: const Key('idiom-ai-error'),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: CN.surfaceHigh, borderRadius: BorderRadius.circular(12), border: Border.all(color: CN.border)),
              child: Row(children: [
                Icon(Icons.cloud_off_rounded, size: 18, color: CN.textDim),
                const SizedBox(width: 8),
                Expanded(child: txt(_error!, size: 12.5, c: CN.textDim)),
              ]),
            ),
          ),
        if (r != null)
          AnimatedSize(
            duration: CN.fast,
            child: Container(
              key: const Key('idiom-ai-answer'),
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: CN.surfaceHigh,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: CN.accent.withValues(alpha: 0.55)),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(Icons.auto_awesome_rounded, size: 16, color: CN.accentText),
                  const SizedBox(width: 6),
                  Expanded(child: txt(fa ? kIdiomAiLabelFa : kIdiomAiLabelJa, size: 12, w: FontWeight.w800, c: CN.warning)),
                ]),
                if (r.refused)
                  part(fa ? 'توضیح داده نمی‌شود' : '説明しません', fa ? 'این عبارت توهین قومی یا مذهبی است و توضیح داده نمی‌شود.' : 'この言葉は民族・宗教への侮辱なので説明しません。')
                else ...[
                  part(fa ? 'معنی' : '意味', r.meaning),
                  part(fa ? 'چطور به کار می‌رود' : '使い方', r.usage),
                  part(fa ? 'کی می‌گوییم' : 'どんなときに言う？', r.when),
                  if (r.exampleText.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        txt(fa ? 'مثال' : '例文', size: 12, w: FontWeight.w800, c: CN.accentText),
                        const SizedBox(height: 2),
                        src(r.exampleText),
                        if (r.exampleTranslation.isNotEmpty) txt(r.exampleTranslation, size: 13.5, c: CN.textDim),
                      ]),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      txt(e.lang == 'fa' ? (fa ? 'نزدیک‌ترین مثل ژاپنی' : '近い日本語のことわざ') : (fa ? 'نزدیک‌ترین مثل فارسی' : '近いペルシア語の言い方'),
                          size: 12, w: FontWeight.w800, c: CN.accentText),
                      const SizedBox(height: 2),
                      if (r.equivalent.isEmpty)
                        txt(fa ? 'هوش مصنوعی معادل مطمئنی نمی‌شناسد.' : 'AIには確かな同じ意味の表現がわかりません。', size: 13.5, c: CN.textDim)
                      else if (e.lang == 'fa') ...[
                        Text(r.equivalent, key: const Key('idiom-ai-equiv'), style: JaText.style(size: 16, weight: FontWeight.w700, color: CN.text)),
                        if (r.equivalentReading.isNotEmpty) Text(r.equivalentReading, style: JaText.style(size: 12.5, color: CN.textDim)),
                      ] else
                        Text(r.equivalent, key: const Key('idiom-ai-equiv'), textDirection: TextDirection.rtl, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: CN.text, height: 1.6)),
                    ]),
                  ),
                ],
              ]),
            ),
          ),
      ]),
    );
  }
}
