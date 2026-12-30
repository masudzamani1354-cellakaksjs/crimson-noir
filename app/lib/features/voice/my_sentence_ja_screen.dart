// 「じぶんの文」 — the Japanese side's twin of «جمله‌ی خودم» (parity, 2026-12-31): a Japanese speaker writes their
// own sentence (Japanese or Persian), gets it in natural Persian with /v1/converse, and learns it right there with
// Sentence DNA (every piece with its Finglish, role and meaning in Japanese, the verb built up, ezafe / pronoun
// endings / spoken → written, register, the tree, karaoke while it plays, flashcards), plus the tone lab, deep
// meaning and 「まねして言う」 on the same sentence, and the other registers the server returned.
// UI in Japanese only; the Persian lines are laid out right to left.
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../audio/widgets/fa_karaoke.dart';
import '../../audio/widgets/voice_picker.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_errors.dart';
import '../../core/services.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import '../../core/widgets/ruby_label.dart';
import '../assistant/assistant_voice_logic.dart' show SpeechUnit;
import '../pronounce/pron_lab.dart' show openPronLab;
import '../study/dna_sheet.dart';
import '../study/learn_widgets.dart' show LangSpeakButton, FlashcardToggle;
import '../study/sentence_dna.dart' show SentenceDnaView;
import '../study/study_routes.dart' show studyPath;

final _faLetter = RegExp(r'[\u0600-\u06FF]');

/// Register names of the variants the server returns (other names are not shown rather than shown in English).
const _styleJa = {
  'very_casual': 'とてもくだけた',
  'casual': 'くだけた',
  'colloquial': '話し言葉',
  'neutral': 'ふつう',
  'polite': 'ていねい',
  'formal': 'かたい・書き言葉',
  'honorific': '敬語',
  'humble': 'けんそん',
  'literary': '文学的',
  'slang': '俗語',
  'vulgar': '乱暴・下品',
};

class MySentenceJaScreen extends StatefulWidget {
  const MySentenceJaScreen({super.key, this.converse});

  /// /v1/converse (tests pass a fake; default: the app's API).
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> body)? converse;

  @override
  State<MySentenceJaScreen> createState() => _MySentenceJaScreenState();
}

class _MySentenceJaScreenState extends State<MySentenceJaScreen> {
  final _c = TextEditingController();
  bool _busy = false;
  String? _error;
  Map<String, dynamic>? _res;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>> _converse(Map<String, dynamic> body) {
    if (widget.converse != null) return widget.converse!(body);
    final api = AppServices.isReady ? AppServices.I.api : null;
    if (api is! VoiceApi) throw StateError('会話サービスが使えません。');
    return (api as VoiceApi).converse(body);
  }

  Future<void> _go() async {
    final text = _c.text.trim();
    if (text.isEmpty || _busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _res = null;
    });
    try {
      final isFa = _faLetter.hasMatch(text);
      final j = await _converse({'text': text, 'from': isFa ? 'fa' : 'ja', 'to': isFa ? 'ja' : 'fa', 'want_variants': true});
      if (!mounted) return;
      setState(() => _res = j);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.kind.titleFa);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  TextStyle _faStyle(double size, {Color? color, FontWeight weight = FontWeight.w700}) =>
      TextStyle(fontFamily: CN.faFont, fontFamilyFallback: const [CN.jaFont], fontSize: size, fontWeight: weight, color: color ?? CN.text, height: 1.6);

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 8),
        child: RubyLabel(t, style: JaText.style(size: 14.5, weight: FontWeight.w800, color: CN.accentText)),
      );

  @override
  Widget build(BuildContext context) {
    final r = _res;
    final fa = (r?['persian'] as String? ?? '').trim();
    final ja = (r?['japanese'] as String? ?? '').trim();
    final variants = [for (final v in (r?['variants'] as List? ?? const [])) if (v is Map && (v['fa'] as String? ?? '').trim().isNotEmpty) v];
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Scaffold(
        appBar: AppBar(title: RubyLabel('じぶんの文《ぶん》', style: JaText.style(size: 18, weight: FontWeight.w700)), actions: const [VoiceMenuButton()]),
        body: ListView(
          padding: cnPagePadding(context, top: 8),
          children: [
            RubyLabel('自分《じぶん》の言《い》いたいことを、日本語《にほんご》かペルシア語《ご》で一文《いちぶん》書《か》いてください。自然《しぜん》なペルシア語《ご》にして、部品《ぶひん》ごとに学《まな》べます。',
                style: JaText.style(size: 13, color: CN.textDim).copyWith(height: 1.6)),
            const SizedBox(height: 10),
            TextField(
              key: const Key('my-ja-input'),
              controller: _c,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(hintText: '例：明日、友だちと映画を見に行きたい'),
            ),
            const SizedBox(height: 8),
            PulseButton(key: const Key('my-ja-go'), label: 'ペルシア語で学ぶ', icon: Icons.school_rounded, loading: _busy, onPressed: _busy ? null : _go),
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: WarnNote(text: _error!)),
            if (r != null && fa.isEmpty) const Padding(padding: EdgeInsets.only(top: 8), child: WarnNote(text: 'サーバーがペルシア語の文を返しませんでした。もう一度押してください。')),
            if (fa.isNotEmpty) ...[
              const SizedBox(height: 14),
              // the sentence: Persian (karaoke while it plays) + Japanese
              Container(
                key: const Key('my-ja-card'),
                padding: const EdgeInsets.all(14),
                decoration: CN.card(radius: 20, glow: CN.accent),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Directionality(
                    textDirection: TextDirection.rtl,
                    child: Row(children: [
                      Expanded(child: FaKaraokeText(fa, style: _faStyle(22), selectable: true)),
                      LangSpeakButton(fa, 'fa', size: 40),
                      FlashcardToggle(lang: 'fa', front: fa, meaning: ja, source: 'my-sentence'),
                    ]),
                  ),
                  if (ja.isNotEmpty)
                    Row(children: [
                      Expanded(child: Text(ja, style: JaText.style(size: 15, color: CN.textDim))),
                      LangSpeakButton(ja, 'ja', size: 30),
                    ]),
                ]),
              ).stagger(0),
              const SizedBox(height: 10),
              Wrap(key: const Key('my-ja-tools'), spacing: 8, runSpacing: 8, children: [
                if (ja.isNotEmpty) DnaChip(ja, key: const Key('my-ja-dna-ja'), label: '日本語の文のDNA'),
                ActionChip(
                  key: const Key('my-ja-tone'),
                  avatar: Icon(Icons.tune_rounded, size: 18, color: CN.accentText),
                  label: const Text('トーンラボ'),
                  onPressed: () => context.push(studyPath('tone', fa)),
                ),
                ActionChip(
                  key: const Key('my-ja-deep'),
                  avatar: Icon(Icons.psychology_alt_rounded, size: 18, color: CN.accentText),
                  label: const Text('深い意味'),
                  onPressed: () => context.push(studyPath('deep', fa)),
                ),
                ActionChip(
                  key: const Key('my-ja-pron'),
                  avatar: Icon(Icons.record_voice_over_rounded, size: 18, color: CN.accentText),
                  label: const Text('まねして言う'),
                  onPressed: () => openPronLab(context, SpeechUnit(lang: 'fa', display: fa, speak: fa, line: 0)),
                ),
              ]).stagger(1),
              // the Persian sentence's DNA right here (one sentence at a time, like the tool)
              _label('ペルシア語の文《ぶん》のDNA'),
              for (final (k, s) in dnaSentences(fa).indexed) Padding(padding: const EdgeInsets.only(bottom: 12), child: SentenceDnaView(key: ValueKey('my-ja-dna-$k-$s'), sentence: s)),
              if (variants.isNotEmpty) ...[
                _label('ほかの言《い》い方《かた》'),
                for (final (k, v) in variants.indexed)
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(12),
                    decoration: CN.card(radius: 16),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      if (_styleJa[v['style']] != null)
                        Text(_styleJa[v['style']]!, style: JaText.style(size: 12.5, weight: FontWeight.w800, color: CN.accentText)),
                      Directionality(
                        textDirection: TextDirection.rtl,
                        child: Row(children: [
                          Expanded(child: FaKaraokeText(v['fa'] as String, style: _faStyle(17))),
                          LangSpeakButton(v['fa'] as String, 'fa', size: 32),
                          DnaButton(v['fa'] as String, size: 32),
                        ]),
                      ),
                      if (v['ja'] is String) Text(v['ja'] as String, style: JaText.style(size: 13, color: CN.textDim)),
                    ]),
                  ).stagger(k + 2),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
