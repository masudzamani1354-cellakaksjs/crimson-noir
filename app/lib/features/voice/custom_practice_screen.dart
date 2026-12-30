// Academy «جمله‌ی خودم» (feedback 2026-12-25, item 5): make YOUR sentence learnable.
// Persian → Japanese or Japanese → Persian with /v1/converse, then, all from real data:
//  ۱ listen + read (karaoke, the app-wide voice), ۲ the full grammar of the sentence from /v1/analyze (sentence map
//  coloured by the engine's part of speech, particles, conjugations, every word), ۳ how it is said (pitch accent and
//  devoiced vowels from the on-device VOICEVOX AudioQuery; particles wa/e/o, long vowels, っ and ん from the romaji
//  engine), ۴ chunked listening, ۵ practice (say it: the phone's recognizer vs the sentence; word order), ۶ writing
//  every character, ۷ the other registers.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../audio/speech_input.dart';
import '../../audio/voice_service.dart';
import '../../audio/widgets/speak.dart';
import '../../audio/widgets/voice_picker.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_errors.dart';
import '../../core/models/models.dart';
import '../../core/services.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import '../../romaji/romaji_engine.dart';
import 'my_sentence_drills.dart';
import 'pronunciation.dart';
import 'sentence_grading.dart';
import '../readings/mecari/mecari_widgets.dart';
import '../study/dna_sheet.dart';
import '../study/learn_core.dart' show L;

final _fa = RegExp(r'[\u0600-\u06FF]');

class CustomPracticeScreen extends StatefulWidget {
  const CustomPracticeScreen({super.key, this.converse, this.analyze, this.audioQuery, this.speech});

  /// /v1/converse (tests pass a fake; default: the app's API).
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> body)? converse;

  /// /v1/analyze (tests pass a fake; default: the app's API).
  final Future<AnalysisResult> Function(String japanese)? analyze;

  /// On-device VOICEVOX AudioQuery (tests pass a fake).
  final AudioQueryLoader? audioQuery;

  /// The phone's speech recognizer (tests pass a fake).
  final SpeechInput? speech;

  @override
  State<CustomPracticeScreen> createState() => _CustomPracticeScreenState();
}

class _CustomPracticeScreenState extends State<CustomPracticeScreen> {
  final _c = TextEditingController();
  bool _busy = false;
  String? _error;
  Map<String, dynamic>? _res;
  AnalysisResult? _analysis;
  String? _analysisError;
  bool _analyzing = false;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>> _converse(Map<String, dynamic> body) {
    if (widget.converse != null) return widget.converse!(body);
    final api = AppServices.isReady ? AppServices.I.api : null;
    if (api is! VoiceApi) throw StateError('سرویس مکالمه در دسترس نیست.');
    return (api as VoiceApi).converse(body);
  }

  Future<AnalysisResult> _analyzeCall(String ja) {
    if (widget.analyze != null) return widget.analyze!(ja);
    if (!AppServices.isReady) throw StateError('سرور تنظیم نشده است.');
    return AppServices.I.api.analyze(ja);
  }

  Future<void> _go() async {
    final text = _c.text.trim();
    if (text.isEmpty || _busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _res = null;
      _analysis = null;
      _analysisError = null;
    });
    try {
      final isFa = _fa.hasMatch(text);
      final j = await _converse({'text': text, 'from': isFa ? 'fa' : 'ja', 'to': isFa ? 'ja' : 'fa', 'want_variants': true});
      if (!mounted) return;
      setState(() => _res = j);
      final ja = (j['japanese'] as String? ?? '').trim();
      if (ja.isNotEmpty) await _analyze(ja);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = '${e.kind.titleFa}: ${e.messageFa ?? ''}');
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _analyze(String ja) async {
    setState(() {
      _analyzing = true;
      _analysisError = null;
    });
    try {
      final a = await _analyzeCall(ja);
      if (mounted) setState(() => _analysis = a);
    } on ApiException catch (e) {
      if (mounted) setState(() => _analysisError = '${e.kind.titleFa}: ${e.messageFa ?? ''}');
    } catch (e) {
      if (mounted) setState(() => _analysisError = '$e');
    } finally {
      if (mounted) setState(() => _analyzing = false);
    }
  }

  List<String> _seg(String k) => [for (final s in (_res?['segments'] as List? ?? const [])) if (s is Map) s[k] as String? ?? ''];

  @override
  Widget build(BuildContext context) {
    final r = _res;
    final ja = (r?['japanese'] as String? ?? '').trim();
    var n = 0;
    String t(String title) => '${_faN(++n)}. $title';
    return Scaffold(
      appBar: AppBar(title: const Text('تمرین جمله‌ی خودم'), actions: const [VoiceMenuButton()]),
      body: ListView(
        padding: cnPagePadding(context, top: 8),
        children: [
          TextField(
            key: const Key('my-sentence-input'),
            controller: _c,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(hintText: 'یک جمله به فارسی یا ژاپنی بنویسید…'),
          ),
          const SizedBox(height: 8),
          PulseButton(label: 'یاد بگیر', icon: Icons.school_rounded, loading: _busy, onPressed: _busy ? null : _go),
          if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: WarnNote(text: _error!)),
          if (r != null && ja.isEmpty) const Padding(padding: EdgeInsets.only(top: 8), child: WarnNote(text: 'سرور جمله‌ی ژاپنی برنگرداند؛ دوباره «یاد بگیر» را بزنید.')),
          if (r != null && ja.isNotEmpty) ...[
            const SizedBox(height: 12),
            CollapsibleSection(
              title: t('شنیدن و خواندن'),
              initiallyExpanded: true,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                KaraokeBlock(japanese: ja, persian: r['persian'] as String?, segmentsJa: _seg('ja'), segmentsFa: _seg('fa')),
                const SizedBox(height: 8),
                // Sentence DNA of both sentences (every piece, its reading, its role, the verb, the register, the tree)
                Wrap(key: const Key('my-dna'), spacing: 8, runSpacing: 8, children: [
                  DnaChip(ja, key: const Key('my-dna-ja'), label: L.t('دی‌ان‌ای جمله‌ی ژاپنی', '日本語の文のDNA')),
                  if ((r['persian'] as String? ?? '').trim().isNotEmpty)
                    DnaChip(r['persian'] as String, key: const Key('my-dna-fa'), label: L.t('دی‌ان‌ای جمله‌ی فارسی', 'ペルシア語の文のDNA')),
                ]),
              ]),
            ).stagger(0),
            CollapsibleSection(
              key: const Key('my-mecari'),
              title: 'فوریگانا و آکسان',
              subtitle: 'Google Mecari، روی گوشی',
              initiallyExpanded: false,
              child: MecariTextView(ja),
            ),
            CollapsibleSection(
              key: const Key('my-grammar'),
              title: t('دستور زبان جمله'),
              initiallyExpanded: true,
              child: _analysis != null
                  ? _GrammarBreakdown(sentence: ja, analysis: _analysis!)
                  : _analyzing
                      ? const Padding(padding: EdgeInsets.all(12), child: Center(child: CNLoader()))
                      : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          if (_analysisError != null) WarnNote(text: _analysisError!),
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: OutlinedButton.icon(onPressed: () => _analyze(ja), icon: const Icon(Icons.account_tree_rounded), label: const Text('تحلیل دستوری')),
                          ),
                        ]),
            ).stagger(1),
            CollapsibleSection(
              key: const Key('my-speech'),
              title: t('تلفظ و قواعد گفتار'),
              initiallyExpanded: true,
              child: _SpeechRules(japanese: ja, loader: widget.audioQuery ?? deviceAudioQuery),
            ).stagger(2),
            CollapsibleSection(title: t('شنیدن تکه‌به‌تکه'), child: _Chunks(japanese: ja)).stagger(3),
            CollapsibleSection(
              key: const Key('my-practice'),
              title: t('تمرین'),
              initiallyExpanded: true,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _SayIt(japanese: ja, speech: widget.speech ?? defaultSpeechInput, targetReading: _analysis == null ? null : readingFromAnalysis(_analysis!)),
                if (_analysis != null && _analysis!.words.length >= 2) ...[
                  const SizedBox(height: 14),
                  _WordOrder(key: ValueKey('order-$ja'), words: [for (final w in _analysis!.words) w.surface]),
                ],
              ]),
            ).stagger(4),
            CollapsibleSection(
              key: const Key('my-write'),
              title: t('خودتان بنویسید'),
              child: WriteItYourself(key: ValueKey('wiy-$ja'), japanese: ja),
            ).stagger(4),
            if (_analysis != null && _analysis!.words.isNotEmpty)
              CollapsibleSection(
                key: const Key('my-exercises'),
                title: t('تمرین‌های همین جمله'),
                child: SentenceExercises(key: ValueKey('ex-$ja'), japanese: ja, analysis: _analysis!, persian: r['persian'] as String?),
              ).stagger(4),
            CollapsibleSection(
              title: t('نوشتن هر حرف'),
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                for (final c in ja.characters.where((c) => RegExp(r'[\u4e00-\u9fff\u3041-\u3096\u30a1-\u30fa]').hasMatch(c)).toSet())
                  ActionChip(label: Text(c, style: JaText.style(size: 20)), onPressed: () => context.push('/academy/practice?char=${Uri.encodeComponent(c)}')),
              ]),
            ).stagger(5),
            if ((r['variants'] as List? ?? const []).isNotEmpty)
              CollapsibleSection(
                title: t('لحن‌های دیگر'),
                child: Column(children: [
                  for (final v in (r['variants'] as List).whereType<Map>().where((v) => v['ja'] is String))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Text(v['label_fa'] as String? ?? v['style'] as String? ?? '', style: TextStyle(color: CN.accentText, fontWeight: FontWeight.w700)),
                          KaraokeBlock(japanese: v['ja'] as String, persian: v['fa'] as String?, jaSize: 17, trailing: DnaButton(v['ja'] as String, size: 32)),
                        ]),
                      ),
                ]),
              ).stagger(6),
          ],
        ],
      ),
    );
  }
}

String _faN(int n) => '$n'.replaceAllMapped(RegExp(r'\d'), (m) => '۰۱۲۳۴۵۶۷۸۹'[int.parse(m[0]!)]);

const _formalityFa = {
  'very_casual': 'خیلی خودمانی',
  'casual': 'خودمانی',
  'neutral': 'خنثی',
  'polite': 'مؤدبانه',
  'honorific': 'احترام (سونکیگو)',
  'humble': 'فروتنانه (کنجوگو)',
  'literary': 'ادبی',
  'vulgar': 'رکیک / بی‌ادبانه',
};

/// The whole grammar of the sentence from /v1/analyze: a sentence map coloured by part of speech (the app's own
/// analyzer), then particles, conjugated forms and every word in full.
class _GrammarBreakdown extends StatelessWidget {
  const _GrammarBreakdown({required this.sentence, required this.analysis});
  final String sentence;
  final AnalysisResult analysis;

  @override
  Widget build(BuildContext context) {
    final words = analysis.words;
    if (words.isEmpty) return const WarnNote(text: 'تحلیل کلمه‌به‌کلمه‌ای از سرور نیامد.');
    return FutureBuilder<RomajiResult>(
      future: RomajiMemo.of(sentence),
      builder: (context, snap) {
        final cls = snap.data == null ? List.filled(words.length, WordClass.other) : classifyWords(sentence, words, snap.data!);
        final idx = List.generate(words.length, (i) => i);
        final particles = idx.where((i) => cls[i] == WordClass.particle).toList();
        final conj = idx.where((i) => (words[i].formationFa ?? '').trim().isNotEmpty).toList();
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _label('نقشه‌ی جمله'),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Wrap(spacing: 6, runSpacing: 8, children: [
              for (final i in idx)
                Container(
                  key: Key('map-$i'),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: cls[i].color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: cls[i].color.withValues(alpha: 0.55)),
                  ),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(words[i].surface, style: JaText.style(size: 17, weight: FontWeight.w700)),
                    Text(cls[i].fa, style: TextStyle(fontSize: 9.5, color: CN.textDim), textDirection: TextDirection.rtl),
                  ]),
                ),
            ]),
          ),
          if (particles.isNotEmpty) ...[
            _label('حرف‌های اضافه (particles)'),
            for (final i in particles) _brief(words[i], words[i].grammarRoleFa, words[i].usageFa),
          ],
          if (conj.isNotEmpty) ...[
            _label('صرف و ساخت'),
            for (final i in conj)
              _brief(
                words[i],
                [if ((words[i].lemma ?? '').isNotEmpty && words[i].lemma != words[i].surface) 'شکل فرهنگ لغت: ${words[i].lemma}', words[i].formationFa].whereType<String>().join(' — '),
                null,
              ),
          ],
          _label('همه‌ی کلمه‌ها'),
          for (final i in idx) _WordCard(word: words[i], cls: cls[i]),
          for (final h in analysis.honorificsFa) GoldNote(text: h),
          for (final u in analysis.uncertaintyFa) WarnNote(text: u),
        ]);
      },
    );
  }

  static Widget _label(String s) => Padding(
    padding: const EdgeInsets.only(top: 10, bottom: 6),
    child: Text(s, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: CN.accentText)),
  );

  static Widget _brief(WordAnalysis w, String? a, String? b) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(
        constraints: const BoxConstraints(minWidth: 44),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: CN.surfaceHigh, borderRadius: BorderRadius.circular(8)),
        child: Text(w.surface, textAlign: TextAlign.center, style: JaText.style(size: 16, weight: FontWeight.w700)),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if ((a ?? '').isNotEmpty) FaText(a!, size: 13.5),
          if ((b ?? '').isNotEmpty) FaText(b!, size: 12.5, color: CN.textDim),
        ]),
      ),
    ]),
  );
}

class _WordCard extends StatelessWidget {
  const _WordCard({required this.word, required this.cls});
  final WordAnalysis word;
  final WordClass cls;
  @override
  Widget build(BuildContext context) {
    final w = word;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: CN.surface,
        borderRadius: BorderRadius.circular(12),
        border: BorderDirectional(start: BorderSide(color: cls.color, width: 3)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: KaraokeBlock(japanese: w.surface, jaSize: 18)),
          if (_formalityFa[w.formality] != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: CN.surfaceHigh, borderRadius: BorderRadius.circular(8)),
              child: Text(_formalityFa[w.formality]!, style: TextStyle(fontSize: 11, color: CN.textDim)),
            ),
        ]),
        if ((w.readingKana ?? '').isNotEmpty) FaText('خوانش: ${w.readingKana}', size: 12.5, color: CN.textDim),
        if ((w.lemma ?? '').isNotEmpty && w.lemma != w.surface) FaText('شکل فرهنگ لغت: ${w.lemma}', size: 12.5, color: CN.textDim),
        if ((w.meaningFa ?? '').isNotEmpty) FaText('معنی: ${w.meaningFa}', size: 14),
        if ((w.grammarRoleFa ?? '').isNotEmpty) FaText('نقش: ${w.grammarRoleFa}', size: 13.5, color: CN.accentText),
        if ((w.formationFa ?? '').isNotEmpty) FaText('ساخت: ${w.formationFa}', size: 13),
        if ((w.usageFa ?? '').isNotEmpty) FaText('کاربرد: ${w.usageFa}', size: 12.5, color: CN.textDim),
      ]),
    );
  }
}

/// Pitch accent + devoicing (on-device VOICEVOX) and the reading rules of this sentence (romaji engine).
class _SpeechRules extends StatefulWidget {
  const _SpeechRules({required this.japanese, required this.loader});
  final String japanese;
  final AudioQueryLoader loader;
  @override
  State<_SpeechRules> createState() => _SpeechRulesState();
}

class _SpeechRulesState extends State<_SpeechRules> {
  late Future<(Map<String, dynamic>?, String?)> _q = widget.loader(widget.japanese);
  late Future<RomajiResult> _r = RomajiMemo.of(widget.japanese);

  @override
  void didUpdateWidget(covariant _SpeechRules old) {
    super.didUpdateWidget(old);
    if (old.japanese != widget.japanese) {
      _q = widget.loader(widget.japanese);
      _r = RomajiMemo.of(widget.japanese);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FutureBuilder<(Map<String, dynamic>?, String?)>(
        future: _q,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const Padding(padding: EdgeInsets.all(8), child: Center(child: CNLoader(size: 12)));
          final (q, why) = snap.data ?? (null, 'الگوی زیروبمی در دسترس نیست.');
          if (q == null) return WarnNote(key: const Key('pitch-unavailable'), text: why ?? 'الگوی زیروبمی در دسترس نیست.');
          final phrases = parseAudioQuery(q);
          final devoiced = [for (final p in phrases) for (final m in p.moras) if (m.devoiced) m.text];
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('آهنگ (زیروبمی) هر گروه آوایی — H بالا، L پایین؛ خط کم‌رنگ زیروبمیِ خودِ صدا است:', style: TextStyle(fontSize: 12.5, color: CN.textDim)),
            const SizedBox(height: 8),
            for (final (i, p) in phrases.indexed)
              Padding(
                key: Key('pitch-$i'),
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SingleChildScrollView(scrollDirection: Axis.horizontal, child: PitchPhraseView(phrase: p)),
                  Text(p.typeFa + (p.question ? ' · لحن پرسشی (بالا رفتن در آخر)' : ''), style: TextStyle(fontSize: 11.5, color: CN.textFaint)),
                ]),
              ),
            if (devoiced.isNotEmpty)
              GoldNote(text: 'واکه‌ی بی‌واک: در ${devoiced.map((m) => '«$m»').join('، ')} واکه تقریباً شنیده نمی‌شود (پچ‌پچی)؛ مثلاً です بیشتر «دِس» شنیده می‌شود. این را موتور صدا (Open JTalk) تشخیص داده است.'),
            Text('منبع: موتور VOICEVOX روی گوشی (Open JTalk). الگوی تکیه ممکن است در گویش‌ها فرق کند.', style: TextStyle(fontSize: 11, color: CN.textFaint)),
          ]);
        },
      ),
      const SizedBox(height: 10),
      FutureBuilder<RomajiResult>(
        future: _r,
        builder: (context, snap) {
          final r = snap.data;
          if (r == null) return const SizedBox.shrink();
          final rules = speechRules(r);
          if (rules.isEmpty) return Text('قاعده‌ی خواندن خاصی (wa/e/o، واکه‌ی کشیده، っ یا ん) در این جمله نیست.', style: TextStyle(fontSize: 12.5, color: CN.textDim));
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final s in rules)
              Container(
                key: Key('rule-${s.kind}-${s.surface}'),
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: CN.surface, borderRadius: BorderRadius.circular(12)),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Column(children: [
                    Text(s.surface, style: JaText.style(size: 17, weight: FontWeight.w700)),
                    Text(s.romaji, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: CN.text), textDirection: TextDirection.ltr),
                  ]),
                  const SizedBox(width: 10),
                  Expanded(child: FaText(s.fa, size: 13)),
                  SpeakButton(request: () => SpeakRequest(s.surface, key: 'rule:${s.surface}'), size: 32),
                ]),
              ),
          ]);
        },
      ),
    ]);
  }
}

/// «بگو»: listen to the sentence, say it, and the phone's recognizer checks how close it was (romaji of both, from
/// the app's engine).
class _SayIt extends StatefulWidget {
  const _SayIt({required this.japanese, required this.speech, this.targetReading});
  final String japanese;
  final SpeechInput speech;

  /// The sentence's reading from /v1/analyze (preferred); otherwise the bundled analyzer's.
  final String? targetReading;
  @override
  State<_SayIt> createState() => _SayItState();
}

class _SayItState extends State<_SayIt> {
  bool _listening = false;
  String? _heard;
  SpeechScore? _score;
  String? _note;

  Future<void> _go() async {
    if (_listening) {
      await widget.speech.stop();
      return;
    }
    setState(() {
      _note = null;
      _heard = null;
      _score = null;
    });
    if (!await widget.speech.supports('ja')) {
      if (mounted) setState(() => _note = sttInstallHintFa('ja'));
      return;
    }
    setState(() => _listening = true);
    final r = await widget.speech.listen('ja', onPartial: (t) {
      if (mounted) setState(() => _heard = t);
    });
    if (!mounted) return;
    setState(() => _listening = false);
    switch (r.outcome) {
      case SttOutcome.text:
        final said = r.text.trim();
        if (said.isEmpty) return;
        // both sides as kana readings (backend / bundled analyzer only); a word with no certain reading → no score
        final target = widget.targetReading ?? readingFromRomaji(await RomajiMemo.of(widget.japanese));
        final heard = bare(said) == bare(widget.japanese) && target != null ? [target] : readingsFromRomaji(await RomajiMemo.of(said));
        if (!mounted) return;
        setState(() {
          _heard = said;
          final sc = target == null ? null : bestSpeechScore(target, heard);
          if (sc == null) {
            _note = 'خوانش مطمئنِ ${target == null ? 'جمله' : 'آنچه گفتید'} در دست نیست؛ نمره داده نمی‌شود (حدس زده نمی‌شود).';
          } else {
            _score = sc;
          }
        });
      case SttOutcome.unavailable:
        setState(() => _note = sttInstallHintFa('ja'));
      case SttOutcome.noPermission:
        setState(() => _note = 'اجازه‌ی میکروفون داده نشده است.');
      case SttOutcome.error:
        setState(() => _note = 'تشخیص گفتار گوشی خطا داد (${r.error ?? ''}). دوباره بگویید.');
      case SttOutcome.cancelled:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _score;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('بشنوید و بلند تکرار کنید', style: TextStyle(fontWeight: FontWeight.w800, color: CN.text)),
      const SizedBox(height: 6),
      Row(children: [
        SpeakButton(request: () => SpeakRequest(widget.japanese, key: 'say:${widget.japanese}'), size: 44, tooltip: 'شنیدن جمله'),
        const SizedBox(width: 10),
        FilledButton.icon(
          key: const Key('say-mic'),
          style: FilledButton.styleFrom(backgroundColor: _listening ? CN.primary : CN.audio, foregroundColor: _listening ? CN.onPrimary : CN.onAudio),
          onPressed: _go,
          icon: Icon(_listening ? Icons.stop_rounded : Icons.mic_rounded),
          label: Text(_listening ? 'پایان' : 'حالا شما بگویید'),
        ),
      ]),
      if (_heard != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text('شنیده شد: $_heard', key: const Key('say-heard'), style: JaText.style(size: 15))),
      if (s != null) Padding(padding: const EdgeInsets.only(top: 6), child: SpeechScoreView(score: s)),
      if (_note != null) Padding(padding: const EdgeInsets.only(top: 8), child: WarnNote(key: const Key('say-note'), text: _note!)),
    ]);
  }
}

/// Put the words of the sentence back in order (the words of /v1/analyze).
class _WordOrder extends StatefulWidget {
  const _WordOrder({super.key, required this.words});
  final List<String> words;
  @override
  State<_WordOrder> createState() => _WordOrderState();
}

class _WordOrderState extends State<_WordOrder> {
  late List<int> _pool;
  final List<int> _picked = [];
  bool? _ok;

  @override
  void initState() {
    super.initState();
    _shuffle();
  }

  void _shuffle() {
    final rnd = math.Random();
    _pool = List.generate(widget.words.length, (i) => i);
    // a different order from the sentence whenever possible
    for (var tries = 0; tries < 8; tries++) {
      _pool.shuffle(rnd);
      if (widget.words.length < 2 || _pool.map((i) => widget.words[i]).join() != widget.words.join()) break;
    }
    _picked.clear();
    _ok = null;
  }

  @override
  Widget build(BuildContext context) {
    Widget chip(int i, VoidCallback onTap, {bool faded = false}) => Padding(
      padding: const EdgeInsets.all(3),
      child: ActionChip(
        key: Key('wo-${faded ? 'a' : 'p'}-$i'),
        label: Text(widget.words[i], style: JaText.style(size: 16, color: faded ? CN.textDisabled : null)),
        onPressed: faded ? null : onTap,
      ),
    );
    final done = _picked.length == widget.words.length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('کلمه‌ها را به ترتیب درست بزنید', style: TextStyle(fontWeight: FontWeight.w800, color: CN.text)),
      const SizedBox(height: 6),
      Container(
        key: const Key('wo-answer'),
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: CN.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: _ok == null ? CN.border : (_ok! ? CN.success : CN.error)),
        ),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Wrap(children: [for (final i in _picked) chip(i, () => setState(() {
            _picked.remove(i);
            _ok = null;
          }))]),
        ),
      ),
      const SizedBox(height: 6),
      Directionality(
        textDirection: TextDirection.ltr,
        child: Wrap(children: [for (final i in _pool) chip(i, () => setState(() => _picked.add(i)), faded: _picked.contains(i))]),
      ),
      Row(children: [
        FilledButton(
          key: const Key('wo-check'),
          onPressed: done ? () => setState(() => _ok = _picked.map((i) => widget.words[i]).join() == widget.words.join()) : null,
          child: const Text('بررسی'),
        ),
        const SizedBox(width: 8),
        TextButton(onPressed: () => setState(_shuffle), child: const Text('از نو')),
        const Spacer(),
        if (_ok != null)
          Text(_ok! ? 'درست است!' : 'نه هنوز — دوباره امتحان کنید.', key: const Key('wo-result'), style: TextStyle(fontWeight: FontWeight.w800, color: _ok! ? CN.success : CN.errorText)),
      ]),
    ]);
  }
}

/// Word-group chunks of the sentence, each with its own speaker (listen part by part, then the whole).
class _Chunks extends StatelessWidget {
  const _Chunks({required this.japanese});
  final String japanese;
  @override
  Widget build(BuildContext context) {
    return FutureBuilder<RomajiResult>(
      future: RomajiMemo.of(japanese),
      builder: (context, snap) {
        final r = snap.data;
        if (r == null) return const LinearProgressIndicator(minHeight: 2);
        // join particles / punctuation onto the previous word: short, natural listening chunks
        final chunks = <String>[];
        for (final t in r.tokens) {
          if (t.surface.trim().isEmpty) continue;
          final attach = chunks.isNotEmpty && (t.pos == '助詞' || t.pos == '助動詞' || t.reading == null);
          if (attach) {
            chunks[chunks.length - 1] += t.surface;
          } else {
            chunks.add(t.surface);
          }
        }
        return Wrap(spacing: 8, runSpacing: 8, children: [
          for (final c in chunks)
            Container(
              padding: const EdgeInsetsDirectional.fromSTEB(10, 4, 4, 4),
              decoration: BoxDecoration(color: CN.surface, borderRadius: BorderRadius.circular(14)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(c, style: JaText.style(size: 17)),
                SpeakButton(request: () => SpeakRequest(c, key: 'chunk:$c'), size: 32),
              ]),
            ),
        ]);
      },
    );
  }
}
