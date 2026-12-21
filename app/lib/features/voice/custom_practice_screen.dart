// Academy: practise YOUR sentence. Persian → Japanese, Japanese → Persian; then learn the Japanese part by part:
// chunked listening, reading with exact romaji, writing every kanji/kana (stroke practice), the three registers
// (polite / casual / rude) and a grammar breakdown of the sentence.
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../audio/voice_service.dart';
import '../../audio/widgets/speak.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_errors.dart';
import '../../core/models/models.dart';
import '../../core/services.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import '../../romaji/romaji_engine.dart';

final _fa = RegExp(r'[\u0600-\u06FF]');

class CustomPracticeScreen extends StatefulWidget {
  const CustomPracticeScreen({super.key});
  @override
  State<CustomPracticeScreen> createState() => _CustomPracticeScreenState();
}

class _CustomPracticeScreenState extends State<CustomPracticeScreen> {
  final _c = TextEditingController();
  bool _busy = false;
  String? _error;
  Map<String, dynamic>? _res;
  AnalysisResult? _analysis;
  bool _analyzing = false;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    final text = _c.text.trim();
    if (text.isEmpty || !AppServices.isReady) return;
    final api = AppServices.I.api;
    setState(() {
      _busy = true;
      _error = null;
      _res = null;
      _analysis = null;
    });
    try {
      final isFa = _fa.hasMatch(text);
      if (api is! VoiceApi) throw StateError('API');
      final j = await (api as VoiceApi).converse({'text': text, 'from': isFa ? 'fa' : 'ja', 'to': isFa ? 'ja' : 'fa', 'want_variants': true});
      setState(() => _res = j);
    } on ApiException catch (e) {
      setState(() => _error = '${e.kind.titleFa}: ${e.messageFa ?? ''}');
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _analyze(String ja) async {
    setState(() => _analyzing = true);
    try {
      final a = await AppServices.I.api.analyze(ja);
      if (mounted) setState(() => _analysis = a);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = '${e.kind.titleFa}: ${e.messageFa ?? ''}');
    } finally {
      if (mounted) setState(() => _analyzing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _res;
    final ja = r?['japanese'] as String? ?? '';
    return Scaffold(
      appBar: AppBar(title: const Text('تمرین جمله‌ی خودم')),
      body: ListView(
        padding: cnPagePadding(context, top: 8),
        children: [
          TextField(
            controller: _c,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(hintText: 'یک جمله به فارسی یا ژاپنی بنویسید…'),
          ),
          const SizedBox(height: 8),
          PulseButton(label: 'یاد بگیر', icon: Icons.school_rounded, loading: _busy, onPressed: _busy ? null : _go),
          if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: WarnNote(text: _error!)),
          if (r != null) ...[
            const SizedBox(height: 12),
            CollapsibleSection(
              title: '۱. خواندن با روماجی',
              child: KaraokeBlock(japanese: ja, persian: r['persian'] as String?, showControls: true, segmentsJa: [for (final s in (r['segments'] as List? ?? const [])) (s as Map)['ja'] as String? ?? ''], segmentsFa: [for (final s in (r['segments'] as List? ?? const [])) (s as Map)['fa'] as String? ?? '']),
            ),
            CollapsibleSection(title: '۲. شنیدن تکه‌به‌تکه', child: _Chunks(japanese: ja)),
            CollapsibleSection(
              title: '۳. نوشتن هر حرف',
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                for (final c in ja.characters.where((c) => RegExp(r'[\u4e00-\u9fff\u3041-\u3096\u30a1-\u30fa]').hasMatch(c)).toSet())
                  ActionChip(label: Text(c, style: JaText.style(size: 20)), onPressed: () => context.push('/academy/practice?char=${Uri.encodeComponent(c)}')),
              ]),
            ),
            CollapsibleSection(
              title: '۴. سه لحن',
              child: Column(children: [
                for (final st in const ['polite', 'casual', 'rude', 'vulgar'])
                  for (final v in (r['variants'] as List? ?? const []).cast<Map>().where((v) => v['style'] == st))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Text(v['label_fa'] as String? ?? st, style: const TextStyle(color: CN.gold, fontWeight: FontWeight.w700)),
                        KaraokeBlock(japanese: v['ja'] as String, persian: v['fa'] as String?, jaSize: 17),
                      ]),
                    ),
              ]),
            ),
            CollapsibleSection(
              title: '۵. دستور زبانِ همین جمله',
              child: _analysis == null
                  ? Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: OutlinedButton.icon(
                        onPressed: _analyzing ? null : () => _analyze(ja),
                        icon: _analyzing ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.account_tree_rounded),
                        label: const Text('تحلیل دستوری'),
                      ),
                    )
                  : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      for (final w in _analysis!.words)
                        Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(color: CN.graphite, borderRadius: BorderRadius.circular(12)),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            KaraokeBlock(japanese: w.surface, jaSize: 18),
                            if (w.meaningFa != null) FaText('معنی: ${w.meaningFa}', size: 14),
                            if (w.grammarRoleFa != null) FaText('نقش: ${w.grammarRoleFa}', size: 13.5, color: CN.gold),
                            if (w.formationFa != null) FaText('ساخت: ${w.formationFa}', size: 13),
                          ]),
                        ),
                    ]),
            ),
          ],
        ],
      ),
    );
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
              decoration: BoxDecoration(color: CN.graphite, borderRadius: BorderRadius.circular(14)),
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
