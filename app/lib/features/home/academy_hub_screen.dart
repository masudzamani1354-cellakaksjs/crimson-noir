import 'dart:convert';

import '../course/course_screens.dart' show CourseHeroCard;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../audio/voice_prefs.dart';
import '../../audio/voice_service.dart';
import '../../audio/widgets/speak.dart';
import '../../audio/widgets/voice_picker.dart';
import '../../core/mode/app_side.dart';
import '../../core/off_main.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import '../study/study_entry.dart';
import '../learn/learn_hub_section.dart';
import '../voice/content.dart';
import '../../core/widgets/ruby_label.dart';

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
    // «کشوهای جدا»: the Japanese-speaker side has its own Academy (what it learns: Persian); nothing of the
    // Japanese-learning sections below shows there.
    if (AppSide.of(context) == AppSide.ja) return const _JaAcademy();
    var i = 0;
    return Scaffold(
      appBar: AppBar(title: const Text('آکادمی'), actions: const [VoiceMenuButton(), NetIndicator(compact: true)]),
      body: ListView(
        padding: cnPagePadding(context, top: 8),
        children: [
          const Padding(padding: EdgeInsets.only(bottom: 10), child: CourseHeroCard()),
          _HubCard(
            key: const Key('academy-ai'),
            glyph: 'AI',
            title: 'هوش مصنوعی',
            subtitle: 'سؤال درباره‌ی ژاپنی، فارسی، فرهنگ، قوانین و طرز کار برنامه',
            isNew: true,
            onTap: () => context.push('/ai'),
          ).stagger(i++),
          _HubCard(
            key: const Key('academy-culture-top'),
            glyph: '礼',
            title: 'آداب و فرهنگ',
            subtitle: 'پل فرهنگی ایران و ژاپن: آداب معاشرت، تعارف، رسم‌ها',
            isNew: true,
            onTap: () => context.push('/learn/culture'),
          ).stagger(i++),
          _HubCard(
            key: const Key('academy-cooking-top'),
            glyph: '料',
            title: 'آشپزی و شیرینی',
            subtitle: 'بیش از ۱۰۰ شیرینی و غذای ژاپنی: مواد، طرز تهیه، جایگزین مواد، عکس',
            isNew: true,
            onTap: () => context.push('/learn/cooking'),
          ).stagger(i++),
          _HubCard(
            key: const Key('academy-laws-top'),
            glyph: '法',
            title: 'قوانین',
            subtitle: 'قوانین روزمره‌ی ژاپن به زبان ساده: ویزا، کار، رانندگی، پلیس… با مقایسه با ایران',
            isNew: true,
            onTap: () => context.push('/laws'),
          ).stagger(i++),
          _HubCard(
            key: const Key('academy-ency-top'),
            glyph: '百',
            title: 'دانشنامه',
            subtitle: 'صدها مقاله درباره‌ی تاریخ، چهره‌ها، شهرها، جشن‌ها و فرهنگ ژاپن؛ با عکس و منبع',
            isNew: true,
            onTap: () => context.push('/learn/ency'),
          ).stagger(i++),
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
                  key: const Key('academy-slang'),
                  glyph: '俗',
                  title: 'اصطلاحات',
                  subtitle: 'عامیانه، جوونانه، اینترنتی، لهجه‌ها و فحش‌ها؛ ژاپنی و فارسی، بدون سانسور',
                  audio: 'هر واژه و مثال با صدا · آزمونک · نشان‌کردن',
                  onTap: () => context.push('/slang'),
                ).stagger(i + 3),
                _HubCard(
                  key: const Key('academy-kinaye'),
                  glyph: '慣',
                  title: 'کنایه',
                  subtitle: 'کنایه‌ها و اصطلاح‌های ژاپنی: معنی کلمه‌به‌کلمه، معنی واقعی، مثال',
                  audio: 'با صدا · آزمونک · بدون سانسور',
                  onTap: () => context.push('/kinaye'),
                ).stagger(i + 3),
                _HubCard(
                  key: const Key('academy-proverbs'),
                  glyph: '諺',
                  title: 'ضرب‌المثل',
                  subtitle: 'ضرب‌المثل و چهارکانجی ژاپنی، با مثل همسان فارسی اگر واقعاً باشد',
                  audio: 'با صدا · آزمونک',
                  onTap: () => context.push('/proverbs'),
                ).stagger(i + 3),
                _HubCard(
                  key: const Key('academy-my-sentence'),
                  glyph: '私',
                  title: 'جمله‌ی خودم',
                  subtitle: 'جمله‌ات را بنویس: دستور زبان کامل، قواعد تلفظ، شنیدن و تمرین',
                  audio: 'با صدای انتخابی شما ساخته و پخش می‌شود',
                  onTap: () => context.push('/my-sentence'),
                ).stagger(i + 4),
              ]);
            },
          ),
          const SizedBox(height: 10),
          // learning tools (split translation, furigana, deep meaning, flashcards, tone lab, sentence DNA)
          const LearnToolsSection(),
          LearnHubSection(start: i + 4),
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

  /// Counts come from the bundled content, decoded and counted on a background isolate; only the numbers and
  /// three sample lines come back (audit 2026-12-27: the hub used to keep the whole decoded 5 MB grammar file in
  /// memory for the rest of the session just to show counts).
  static Future<_AudioStats> _load() async {
    Future<String> raw(String n) async {
      try {
        return await ContentStore.bundle.loadString('assets/content/$n.json', cache: false);
      } catch (_) {
        return '{}';
      }
    }

    final (g, d, p) = await (raw('grammar'), raw('dialogues'), raw('phrasebook')).wait;
    final c = await _countContentInBackground(g, d, p);
    Map<String, dynamic>? m(Object? x) => x is Map ? x.cast<String, dynamic>() : null;
    final (ex, line, ph) = (m(c['grammarSample']), m(c['dialogueSample']), m(c['phraseSample']));
    SpeakRequest Function()? sample(Map<String, dynamic>? m, SpeakRequest Function(Map<String, dynamic>) f) => m == null ? null : () => f(m);
    return _AudioStats(
      grammarReady: c['grammarReady'] as int,
      grammarExamples: c['grammarExamples'] as int,
      dialogues: c['dialogues'] as int,
      dialogueLines: c['dialogueLines'] as int,
      phrases: c['phrases'] as int,
      scenarios: c['scenarios'] as int,
      grammarSample: sample(ex, (e) => SpeakRequest(e['ja'] as String, clipId: e['id'] as String, key: 'hub:grammar')),
      dialogueSample: sample(
        line,
        (l) => SpeakRequest(
          l['ja'] as String,
          clipId: l['id'] as String?,
          key: 'hub:dialogue',
          character: true,
          voice: VoiceSelection(slot: l['slot'] as String? ?? 'f_young', emotion: l['emotion'] as String? ?? 'neutral'),
        ),
      ),
      phraseSample: sample(ph, (it) => SpeakRequest(it['ja'] as String, clipId: it['id'] as String?, clipSlotSuffix: true, key: 'hub:phrase')),
    );
  }
}

Future<Map<String, Object?>> _countContentInBackground(String g, String d, String p) =>
    OffMain.run(() => countAcademyContent(g, d, p), debugName: 'cn-academy-counts');

/// Counts of the bundled grammar / dialogue / phrasebook content plus the first line of each (for the sample
/// button). Pure; runs on a background isolate.
@visibleForTesting
Map<String, Object?> countAcademyContent(String grammarJson, String dialoguesJson, String phrasebookJson) {
  Map<String, dynamic> dec(String s) {
    try {
      final j = jsonDecode(s);
      return j is Map ? j.cast<String, dynamic>() : const {};
    } catch (_) {
      return const {};
    }
  }

  List<Map<String, dynamic>> maps(Object? l) => [for (final m in (l as List? ?? const [])) if (m is Map) m.cast<String, dynamic>()];
  final g = dec(grammarJson), d = dec(dialoguesJson), p = dec(phrasebookJson);
  final ready = maps(g['points']).where((x) => x['ready'] == true).toList();
  final ex = [for (final x in ready) ...maps(x['examples']).where((e) => e['id'] is String)];
  final dl = maps(d['dialogues']);
  final lines = [for (final x in dl) ...maps(x['lines'])];
  final sc = maps(p['scenarios']);
  final ph = [for (final x in sc) ...maps(x['items'])];
  Map<String, Object?>? small(Map<String, dynamic>? m) =>
      m == null ? null : {for (final k in const ['ja', 'id', 'slot', 'emotion']) if (m[k] != null) k: m[k]};
  return {
    'grammarReady': ready.length,
    'grammarExamples': ex.length,
    'dialogues': dl.length,
    'dialogueLines': lines.length,
    'phrases': ph.length,
    'scenarios': sc.length,
    'grammarSample': small(ex.firstOrNull),
    'dialogueSample': small(lines.firstOrNull),
    'phraseSample': small(ph.firstOrNull),
  };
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
          RubyLabel(title, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: CN.accentText)),
          RubyLabel(subtitle, style: TextStyle(fontSize: 12, color: CN.textFaint)),
        ]),
      ),
    ]),
  );
}

class _HubCard extends StatelessWidget {
  const _HubCard({super.key, required this.glyph, required this.title, required this.subtitle, required this.onTap, this.audio, this.sample, this.isNew = false});
  final String glyph, title, subtitle;
  final bool isNew;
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
            Row(children: [
              Flexible(child: RubyLabel(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
              if (isNew) ...[const SizedBox(width: 8), FeatureNewBadge(ja: isJaSide)],
            ]),
            const SizedBox(height: 4),
            RubyLabel(subtitle, style: TextStyle(fontSize: 12.5, color: CN.textDim)),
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
        if (sample != null) SpeakButton(request: sample!, size: 38, tooltip: tr('شنیدن نمونه', '見本を聞く')) else Icon(isJaSide ? Icons.chevron_right_rounded : Icons.chevron_left_rounded, color: CN.textDim),
      ]),
    ),
  );
}

/// Academy of the Japanese-speaker side: the features registered for AppSide.ja in the academy place.
class _JaAcademy extends StatelessWidget {
  const _JaAcademy();
  @override
  Widget build(BuildContext context) {
    // laws have their own tile at the top
    final fs = [for (final f in SideFeatures.forSide(AppSide.ja, SidePlace.academy)) if (f.id != 'laws-ja') f];
    return Scaffold(
      key: const Key('academy-ja'),
      appBar: AppBar(title: const RubyLabel('ペルシア語《ご》を学《まな》ぶ'), actions: const [VoiceMenuButton(), NetIndicator(compact: true)]),
      body: ListView(
        padding: cnPagePadding(context, top: 8),
        children: [
          const Padding(padding: EdgeInsets.only(bottom: 10), child: CourseHeroCard()),
          _HubCard(
            key: const Key('academy-ja-culture-top'),
            glyph: '礼',
            title: '文化とマナー',
            subtitle: 'イランと日本の文化：マナー、タアーロフ、習慣',
            isNew: true,
            onTap: () => context.push('/ja/learn/culture'),
          ),
          _HubCard(
            key: const Key('academy-ja-cooking-top'),
            glyph: '食',
            title: '料理とお菓子（イラン）',
            subtitle: 'イランのおかしと料理100品以上：分量・作り方・材料の代わり・写真',
            isNew: true,
            onTap: () => context.push('/ja/learn/cooking'),
          ),
          _HubCard(
            key: const Key('academy-ja-laws-top'),
            glyph: '法',
            title: '法律《ほうりつ》',
            subtitle: 'イランの毎日《まいにち》の法律：ビザ・お酒《さけ》・服装《ふくそう》・警察《けいさつ》… 日本とのちがいも',
            isNew: true,
            onTap: () => context.push('/ja/laws'),
          ),
          _HubCard(
            key: const Key('academy-ja-ency-top'),
            glyph: '典',
            title: '事典《じてん》',
            subtitle: 'イランの歴史《れきし》・人物《じんぶつ》・都市《とし》・祭《まつ》り・文化の記事《きじ》がたくさん。写真と出典つき',
            isNew: true,
            onTap: () => context.push('/ja/learn/ency'),
          ),
          _SectionHeader(
            key: const Key('academy-section-fa'),
            icon: Icons.school_rounded,
            title: 'ペルシア語《ご》',
            subtitle: '説明《せつめい》はぜんぶ日本語《にほんご》です',
          ).stagger(0),
          for (final (k, f) in fs.indexed)
            _HubCard(
              key: Key('academy-ja-${f.id}'),
              glyph: f.glyph(AppSide.ja) ?? 'ف',
              title: f.titleJa,
              subtitle: f.subtitleJa,
              isNew: f.isNew,
              onTap: () => f.push ? context.push(f.route) : context.go(f.route),
            ).stagger(k + 1),
          const SizedBox(height: 10),
          // the Persian course (alphabet, writing, grammar, prepositions, taarof, culture, tests): this side only
          LearnHubSectionJa(start: fs.length + 1),
        ],
      ),
    );
  }
}
