import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../audio/voice_prefs.dart';
import '../../audio/voice_service.dart';
import '../../audio/widgets/speak.dart';
import '../../audio/widgets/voice_picker.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import '../voice/content.dart';

/// The Academy tab (feedback 2026-12-25, item 8): two clearly labelled sections.
///  • «نوشتن» — hiragana, katakana, kanji and stroke practice (features/academy).
///  • «زبان و شنیدن» — grammar, dialogues, phrasebook and «جمله‌ی خودم»; every card says how much audio it has
///    (counted from the bundled content) and plays a real sample line from it, in the app-wide voice.
class AcademyHubScreen extends StatelessWidget {
  const AcademyHubScreen({super.key});

  static const _writing = [
    ('hiragana', 'あ', 'آکادمی هیراگانا', '۴۶ حرف پایه + صداداری‌ها؛ ترتیب خطوط متحرک'),
    ('katakana', 'ア', 'آکادمی کاتاکانا', 'برای واژه‌های خارجی و صداها'),
    ('kanji', '漢', 'آکادمی کانجی', 'معنی فارسی، خوانش‌ها، اجزا و سطح آزمون JLPT'),
    ('practice', '筆', 'تمرین نگارش', 'با انگشت بنویسید و خطاهای ترتیب و جهت را ببینید'),
  ];

  @override
  Widget build(BuildContext context) {
    var i = 0;
    return Scaffold(
      appBar: AppBar(title: const Text('آکادمی'), actions: const [VoiceMenuButton(), NetIndicator(compact: true)]),
      body: ListView(
        padding: cnPagePadding(context, top: 8),
        children: [
          _SectionHeader(key: const Key('academy-section-writing'), icon: Icons.draw_rounded, title: 'نوشتن', subtitle: 'حروف و ترتیب خطوط؛ بدون اینترنت').stagger(i++),
          for (final it in _writing)
            _HubCard(
              glyph: it.$2,
              title: it.$3,
              subtitle: it.$4,
              onTap: () => context.go('/academy/${it.$1}'),
            ).stagger(i++),
          const SizedBox(height: 10),
          _SectionHeader(
            key: const Key('academy-section-language'),
            icon: Icons.record_voice_over_rounded,
            title: 'زبان و شنیدن',
            subtitle: 'گرامر، دیالوگ، کتابچه‌ی سفر و جمله‌ی خودم؛ همه با صدا',
          ).stagger(i++),
          FutureBuilder<_AudioStats>(
            initialData: _AudioStats.value,
            future: _AudioStats.load(),
            builder: (context, snap) {
              final s = snap.data;
              return Column(children: [
                _HubCard(
                  key: const Key('academy-grammar'),
                  glyph: '文',
                  title: 'گرامر ژاپنی',
                  subtitle: 'JLPT N5 تا N1: توضیح، مثال صوتی، سه لحن، تمرین و آزمونک',
                  audio: s == null ? null : '${faCount(s.grammarExamples)} مثال صوتی در ${faCount(s.grammarReady)} درس',
                  sample: s?.grammarSample,
                  onTap: () => context.push('/grammar'),
                ).stagger(i),
                _HubCard(
                  key: const Key('academy-dialogues'),
                  glyph: '話',
                  title: 'دیالوگ‌ها',
                  subtitle: 'گفتگوهای صوتی با همه‌ی سن‌ها و یک بخش تخیلی',
                  audio: s == null ? null : '${faCount(s.dialogues)} گفتگو · ${faCount(s.dialogueLines)} جمله‌ی صوتی',
                  sample: s?.dialogueSample,
                  onTap: () => context.push('/dialogues'),
                ).stagger(i + 1),
                _HubCard(
                  key: const Key('academy-phrasebook'),
                  glyph: '旅',
                  title: 'کتابچه‌ی سفر',
                  subtitle: 'جمله‌های آماده برای فرودگاه، هتل، رستوران و…؛ آفلاین',
                  audio: s == null ? null : '${faCount(s.phrases)} جمله‌ی صوتی در ${faCount(s.scenarios)} موقعیت',
                  sample: s?.phraseSample,
                  onTap: () => context.push('/phrasebook'),
                ).stagger(i + 2),
                _HubCard(
                  key: const Key('academy-my-sentence'),
                  glyph: '私',
                  title: 'جمله‌ی خودم',
                  subtitle: 'جمله‌ات را بنویس: دستور زبان کامل، قواعد تلفظ، شنیدن و تمرین',
                  audio: 'با صدای انتخابی شما ساخته و پخش می‌شود',
                  onTap: () => context.push('/my-sentence'),
                ).stagger(i + 3),
              ]);
            },
          ),
          const SizedBox(height: 4),
          const GoldNote(text: 'داده‌های ترتیب خطوط از KanjiVG است و بدون اینترنت کار می‌کند. صدای مثال‌ها همراه برنامه است؛ صدای انتخابی شما (آیکن بلندگو) برای همه‌ی بخش‌ها به کار می‌رود.'),
        ],
      ),
    );
  }
}

/// Counts and one real sample line of each bundled audio section (assets/content/*.json).
class _AudioStats {
  _AudioStats({
    required this.grammarReady,
    required this.grammarExamples,
    required this.dialogues,
    required this.dialogueLines,
    required this.phrases,
    required this.scenarios,
    this.grammarSample,
    this.dialogueSample,
    this.phraseSample,
  });
  final int grammarReady, grammarExamples, dialogues, dialogueLines, phrases, scenarios;
  final SpeakRequest Function()? grammarSample, dialogueSample, phraseSample;

  static Future<_AudioStats>? _cached;
  static _AudioStats? value; // the loaded stats, shown at once when the tab is rebuilt
  static Future<_AudioStats> load() => _cached ??= _load().then((v) => value = v);

  static List<Map<String, dynamic>> _maps(Object? l) => [for (final m in (l as List? ?? const [])) if (m is Map) m.cast<String, dynamic>()];

  static Future<_AudioStats> _load() async {
    Future<Map<String, dynamic>> safe(String n) async {
      try {
        return await ContentStore.load(n);
      } catch (_) {
        return const {};
      }
    }

    final g = await safe('grammar'), d = await safe('dialogues'), p = await safe('phrasebook');
    final ready = _maps(g['points']).where((x) => x['ready'] == true).toList();
    final ex = [for (final x in ready) ..._maps(x['examples']).where((e) => e['id'] is String)];
    final dl = _maps(d['dialogues']);
    final lines = [for (final x in dl) ..._maps(x['lines'])];
    final sc = _maps(p['scenarios']);
    final ph = [for (final x in sc) ..._maps(x['items'])];
    SpeakRequest Function()? sample(Map<String, dynamic>? m, SpeakRequest Function(Map<String, dynamic>) f) => m == null ? null : () => f(m);
    return _AudioStats(
      grammarReady: ready.length,
      grammarExamples: ex.length,
      dialogues: dl.length,
      dialogueLines: lines.length,
      phrases: ph.length,
      scenarios: sc.length,
      grammarSample: sample(ex.firstOrNull, (e) => SpeakRequest(e['ja'] as String, clipId: e['id'] as String, key: 'hub:grammar')),
      dialogueSample: sample(
        lines.firstOrNull,
        (l) => SpeakRequest(
          l['ja'] as String,
          clipId: l['id'] as String?,
          key: 'hub:dialogue',
          character: true,
          voice: VoiceSelection(slot: l['slot'] as String? ?? 'f_young', emotion: l['emotion'] as String? ?? 'neutral'),
        ),
      ),
      phraseSample: sample(ph.firstOrNull, (it) => SpeakRequest(it['ja'] as String, clipId: it['id'] as String?, clipSlotSuffix: true, key: 'hub:phrase')),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({super.key, required this.icon, required this.title, required this.subtitle});
  final IconData icon;
  final String title, subtitle;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 6, 4, 10),
    child: Row(children: [
      Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(color: CN.accent.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(12)),
        child: Icon(icon, size: 20, color: CN.accent),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: CN.accentText)),
          Text(subtitle, style: TextStyle(fontSize: 12, color: CN.textFaint)),
        ]),
      ),
    ]),
  );
}

class _HubCard extends StatelessWidget {
  const _HubCard({super.key, required this.glyph, required this.title, required this.subtitle, required this.onTap, this.audio, this.sample});
  final String glyph, title, subtitle;
  final String? audio;
  final SpeakRequest Function()? sample;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: PressableCard(
      onTap: onTap,
      padding: const EdgeInsets.all(16),
      child: Row(children: [
        Container(
          width: 64,
          height: 64,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: CN.primary.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: CN.primary.withValues(alpha: 0.3)),
          ),
          child: Text(glyph, style: JaText.style(size: 34, weight: FontWeight.w700, color: CN.primary)),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(subtitle, style: TextStyle(fontSize: 12.5, color: CN.textDim)),
            if (audio != null) ...[
              const SizedBox(height: 6),
              Row(children: [
                Icon(Icons.graphic_eq_rounded, size: 15, color: CN.audio),
                const SizedBox(width: 4),
                Flexible(child: Text(audio!, style: TextStyle(fontSize: 11.5, color: CN.textFaint, fontWeight: FontWeight.w600))),
              ]),
            ],
          ]),
        ),
        if (sample != null) SpeakButton(request: sample!, size: 38, tooltip: 'شنیدن نمونه') else Icon(Icons.chevron_left_rounded, color: CN.textDim),
      ]),
    ),
  );
}
