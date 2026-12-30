// «ادبی» / 「ことわざと文学」 (user item 77): one place that groups the sayings of the language being learned —
// Persian side: Japanese ことわざ, 四字熟語, 慣用句 (کنایه) and slang; Japanese side: Persian ضرب‌المثل (everyday and
// from classical poetry), کنایه and slang — each with a few short usage rules in plain words, an example of the day
// taken from the pack itself (meaning exactly as the pack records it; nothing translated here) and a way into the
// full list. The rules are general notes on how each kind of saying is used, written for this screen.
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../app/theme.dart';
import '../../core/mode/app_side.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import '../../core/widgets/ruby_label.dart';
import '../course/course_store.dart' show CourseAge, AgeGroupX;
import '../slang/slang_model.dart';
import '../slang/slang_screen.dart';
import '../slang/slang_store.dart';

/// One group on the screen: a pack (and optionally one of its categories) with its usage rules.
class LitGroup {
  const LitGroup(this.id, this.pack, this.section, this.glyph, this.title, this.rules, {this.cat, this.preferCats = const []});
  final String id, pack, section, glyph, title;

  /// Only this category of the pack (null = the whole pack).
  final String? cat;

  /// Categories the example of the day is picked from (empty = any non-adult, non-rude category).
  final List<String> preferCats;

  /// Short usage rules, in the side's language (ruby markup on the Japanese side).
  final List<String> rules;
}

/// Persian side (learns Japanese): every line in plain Persian.
const kLitFa = <LitGroup>[
  LitGroup('kotowaza', 'proverb-ja', 'proverb', '諺', 'ضرب‌المثل ژاپنی (ことわざ)', [
    'جمله‌ای کوتاه و جاافتاده که یک تجربه یا پند را می‌گوید.',
    'کلمه‌هایش ثابت است؛ همان‌طور که هست بگو و عوضش نکن.',
    'در جمله معمولاً این‌طور می‌آید: «〜ということわざがある» یا «〜と言いますね».',
    'بعضی را فقط تا نیمه می‌گویند و بقیه‌اش را شنونده خودش می‌داند.',
  ], cat: 'kotowaza'),
  LitGroup('yoji', 'proverb-ja', 'proverb', '四', 'چهارکانجی (四字熟語)', [
    'چهار کانجی کنار هم که با هم یک معنی کامل می‌دهند؛ خیلی‌هایشان از ادبیات قدیم چین آمده‌اند.',
    'در نوشته، خبر، سخنرانی و نامه زیاد دیده می‌شود؛ در حرف خودمانی کمتر.',
    'مثل یک اسم به کار می‌رود و گاهی با «だ»، «の»، «な» یا «する» می‌آید.',
  ], cat: 'yoji'),
  LitGroup('kanyouku', 'kinaye-ja', 'kinaye', '慣', 'کنایه (慣用句)', [
    'چند کلمه که با هم معنی تازه‌ای می‌دهند؛ معنی کلمه‌به‌کلمه با معنی واقعی فرق دارد.',
    'فعل آخرش صرف می‌شود (گذشته، منفی، مؤدبانه)، ولی کلمه‌ها و حرف اضافه‌اش عوض نمی‌شود.',
    'خیلی‌هایشان با اعضای بدن ساخته شده‌اند: 手، 口، 顔، 腹…',
    'بعضی غیرمستقیم و مؤدبانه‌اند، برای چیزهایی که رک گفتنشان زشت است.',
  ], preferCats: ['body', 'animal', 'feeling', 'people', 'situation']),
  LitGroup('slang', 'slang-ja', 'slang', '俗', 'زبان عامیانه', [
    'زبان جوان‌ها، اینترنت و حرف خودمانی؛ با غریبه، بزرگ‌تر یا در محیط کار به کار نبر.',
    'فحش و حرف رکیک بدون سانسور آمده تا معنی‌اش را بفهمی؛ برچسب لحن هر کدام را ببین.',
  ]),
];

/// Japanese side (learns Persian): Japanese only, ruby in 《》.
const kLitJa = <LitGroup>[
  LitGroup('zarbolmasal', 'proverb-fa', 'proverb', 'م', 'ペルシア語《ご》のことわざ', [
    '短《みじか》い決《き》まった文《ぶん》で、経験《けいけん》や教《おし》えを言《い》います。',
    '言葉《ことば》を変《か》えずに、そのまま言います。',
    '会話《かいわ》では、前《まえ》に「よく言うように」という意味《いみ》の決まり文句《もんく》をつけることがあります。',
    '日本語《にほんご》に同《おな》じ意味のことわざがあるものと、ないものがあります（カードに書いてあります）。',
  ], cat: 'everyday'),
  LitGroup('classic', 'proverb-fa', 'proverb', 'ش', '古典《こてん》・詩《し》から生《う》まれたことわざ', [
    '古《ふる》い詩《し》や文学《ぶんがく》から生まれたことわざです。',
    '書《か》き言葉《ことば》の形《かたち》のまま言うので、ふだんの話し言葉と少《すこ》しちがいます。',
  ], cat: 'classic'),
  LitGroup('kenaye', 'kinaye-fa', 'kinaye', 'ک', '慣用句《かんようく》・遠回《とおまわ》しな言い方', [
    '言葉どおりの意味と本当《ほんとう》の意味がちがう言い方です。',
    '動詞《どうし》は活用《かつよう》しますが、ほかの言葉は変えません。',
    '体《からだ》を使った表現《ひょうげん》（手、口、目、心…）がたくさんあります。',
  ], preferCats: ['body', 'people', 'situation', 'feeling']),
  LitGroup('slang', 'slang-fa', 'slang', 'خ', 'スラング', [
    'くだけた話し言葉です。目上《めうえ》の人や仕事《しごと》では使《つか》いません。',
    '悪口《わるくち》もそのまま載《の》せています。使う場面《ばめん》に気《き》をつけてください。',
  ]),
];

/// The example of the day for a group: a pack entry within the reader's age group ([maxAge], as in the lists; slang
/// entries start at 14), never from the adult / rude / insult categories, with a meaning; the same one all day.
SlangEntry? litExample(SlangPack pack, LitGroup g, DateTime day, {int maxAge = 14}) {
  bool ok(SlangEntry e) =>
      e.age <= maxAge &&
      !const {'adult', 'sexual', 'rude', 'insult', 'swear'}.contains(e.cat) &&
      (g.cat == null || e.cat == g.cat) &&
      (g.preferCats.isEmpty || g.preferCats.contains(e.cat)) &&
      (e.meaning.isNotEmpty || e.faMeaning.isNotEmpty);
  final pool = [for (final e in pack.entries) if (ok(e)) e];
  if (pool.isEmpty) return null;
  final withEquiv = [for (final e in pool) if (e.equiv != null && !e.equiv!.none) e];
  final from = withEquiv.length >= 10 ? withEquiv : pool;
  final n = day.difference(DateTime(2026)).inDays.abs();
  return from[n % from.length];
}

int litCount(SlangPack pack, LitGroup g) => g.cat == null ? pack.entries.length : pack.entries.where((e) => e.cat == g.cat).length;

class LiteratureScreen extends StatefulWidget {
  const LiteratureScreen({super.key, this.store, this.now});
  final SlangStore? store;
  final DateTime? now;
  @override
  State<LiteratureScreen> createState() => _LiteratureScreenState();
}

class _LiteratureScreenState extends State<LiteratureScreen> {
  late final SlangStore _store = widget.store ?? SlangStore.instance;
  final Map<String, SlangPack> _packs = {};
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final groups = AppSideController.I.value == AppSide.ja ? kLitJa : kLitFa;
    for (final name in {for (final g in groups) g.pack}) {
      try {
        final p = await _store.load(name);
        if (!mounted) return;
        setState(() => _packs[name] = p);
      } catch (e) {
        if (mounted) setState(() => _error = e);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ja = AppSide.of(context) == AppSide.ja;
    final groups = ja ? kLitJa : kLitFa;
    final day = widget.now ?? DateTime.now();
    var i = 0;
    return Scaffold(
      appBar: AppBar(title: ja ? RubyLabel('ことわざと文学《ぶんがく》', style: JaText.style(size: 18, weight: FontWeight.w700)) : const Text('ادبی')),
      body: ListView(
        key: const Key('literature-list'),
        padding: cnPagePadding(context, top: 10),
        children: [
          _Header(ja: ja).stagger(i++),
          const SizedBox(height: 14),
          if (_error != null && _packs.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(ja ? '読《よ》みこめませんでした。' : 'بارگذاری نشد.', style: TextStyle(color: CN.error)),
            ),
          for (final g in groups) ...[
            _GroupCard(group: g, pack: _packs[g.pack], ja: ja, day: day).stagger(i++),
            const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.ja});
  final bool ja;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: CN.card(glow: CN.primary),
        child: Row(children: [
          Text(ja ? 'ادب' : '文', style: ja ? TextStyle(fontSize: 34, fontWeight: FontWeight.w800, color: CN.primary) : JaText.style(size: 42, weight: FontWeight.w700, color: CN.primary))
              .loop((w) => w.animate(onPlay: (c) => loopFew(c, reverse: true)).scaleXY(begin: 0.96, end: 1.04, duration: 1600.ms, curve: Curves.easeInOut)),
          const SizedBox(width: 14),
          Expanded(
            child: ja
                ? RubyLabel('ペルシア語《ご》のことわざ・慣用句《かんようく》・古典《こてん》の言葉《ことば》を一《ひと》つの場所《ばしょ》に。使い方のきまりと、今日《きょう》の一つ。', style: JaText.style(size: 13.5, color: CN.textDim).copyWith(height: 1.6))
                : Text('ضرب‌المثل، چهارکانجی، کنایه و زبان عامیانه‌ی ژاپنی یک‌جا؛ با قاعده‌ی کاربرد هر کدام و یک نمونه‌ی امروز.', style: TextStyle(fontSize: 13.5, color: CN.textDim, height: 1.7)),
          ),
        ]),
      );
}

class _GroupCard extends StatefulWidget {
  const _GroupCard({required this.group, required this.pack, required this.ja, required this.day});
  final LitGroup group;
  final SlangPack? pack;
  final bool ja;
  final DateTime day;
  @override
  State<_GroupCard> createState() => _GroupCardState();
}

class _GroupCardState extends State<_GroupCard> {
  bool _rules = false;

  Widget _t(String s, double size, {FontWeight? weight, Color? color}) => widget.ja
      ? RubyLabel(s, style: JaText.style(size: size, weight: weight ?? FontWeight.w500, color: color ?? CN.text).copyWith(height: 1.6))
      : Text(s, style: TextStyle(fontSize: size, fontWeight: weight, color: color ?? CN.text, height: 1.7));

  void _openAll() => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => SlangScreen(section: widget.group.section, initialCat: widget.group.cat)));

  @override
  Widget build(BuildContext context) {
    final g = widget.group, ja = widget.ja, pack = widget.pack;
    final ex = pack == null ? null : litExample(pack, g, widget.day, maxAge: CourseAge.of(AppSideController.I.value)?.maxAge ?? 14);
    final count = pack == null ? null : litCount(pack, g);
    return Container(
      key: Key('lit-${g.id}'),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      decoration: CN.card(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: Color.alphaBlend(CN.primary.withValues(alpha: 0.16), CN.surface), borderRadius: BorderRadius.circular(14)),
            child: Text(g.glyph, style: TextStyle(fontFamily: CN.jaFont, fontFamilyFallback: const [CN.faFont], fontSize: 22, fontWeight: FontWeight.w800, color: CN.primary)),
          ),
          const SizedBox(width: 12),
          Expanded(child: _t(g.title, 16.5, weight: FontWeight.w800)),
          if (count != null) Text(ja ? '$count' : faDigits(count), style: TextStyle(fontSize: 13, color: CN.textDim, fontWeight: FontWeight.w700)),
        ]),
        const SizedBox(height: 8),
        // usage rules: first one always, the rest on demand (smooth size change)
        AnimatedSize(
          duration: CNMotion.of(context, CNMotion.medium),
          curve: CNMotion.standard,
          alignment: AlignmentDirectional.topStart,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final r in _rules ? g.rules : g.rules.take(1))
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Padding(padding: const EdgeInsets.only(top: 9), child: Icon(Icons.circle, size: 6, color: CN.accent)),
                  const SizedBox(width: 8),
                  Expanded(child: _t(r, 13.5, color: CN.textDim)),
                ]),
              ),
          ]),
        ),
        if (g.rules.length > 1)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: Key('lit-rules-${g.id}'),
              onPressed: () => setState(() => _rules = !_rules),
              icon: AnimatedRotation(turns: _rules ? 0.5 : 0, duration: CNMotion.of(context, CNMotion.short), child: const Icon(Icons.expand_more_rounded, size: 18)),
              label: _t(_rules ? (ja ? 'たたむ' : 'بستن') : (ja ? '使い方《かた》のきまりをもっと見《み》る' : 'قاعده‌های بیشتر'), 13, weight: FontWeight.w700, color: CN.accentText),
            ),
          ),
        if (ex != null) _Example(entry: ex, pack: pack!, ja: ja),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: FilledButton.tonalIcon(
            key: Key('lit-all-${g.id}'),
            onPressed: _openAll,
            icon: Icon(forwardChevron, size: 18),
            iconAlignment: IconAlignment.end, // "go on" chevron after the words (RTL: on the left)
            label: _t(ja ? 'ぜんぶ見る' : 'دیدن همه', 13.5, weight: FontWeight.w800),
          ).pressable(),
        ),
      ]),
    );
  }
}

/// The example of the day, exactly as the pack records it (headword, meaning, equivalent); tap for the full card.
class _Example extends StatelessWidget {
  const _Example({required this.entry, required this.pack, required this.ja});
  final SlangEntry entry;
  final SlangPack pack;

  /// true = Japanese side (the entry is Persian, its meaning Japanese).
  final bool ja;

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final meaning = e.meaning.isNotEmpty ? e.meaning : e.faMeaning;
    final eq = e.equiv;
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 8),
      child: PressableCard(
        key: const Key('lit-example'),
        onTap: () => showSlangDetail(context, e, pack: pack),
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(Icons.wb_sunny_outlined, size: 16, color: CN.accent),
            const SizedBox(width: 6),
            ja ? RubyLabel('今日《きょう》の一つ', style: JaText.style(size: 12, weight: FontWeight.w700, color: CN.accent)) : Text('نمونه‌ی امروز', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: CN.accent)),
          ]),
          const SizedBox(height: 6),
          // the headword in its own language and direction
          ja
              ? Text(e.word, textDirection: TextDirection.rtl, style: const TextStyle(fontFamily: CN.faFont, fontSize: 19, fontWeight: FontWeight.w800))
              // Japanese inside the right-to-left card sits on the card's start (right) edge with the Persian lines
              : Text(e.word, textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: JaText.style(size: 20, weight: FontWeight.w800)),
          if (!ja && e.reading.isNotEmpty && e.reading != e.word) Text(e.reading, textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: TextStyle(fontSize: 12.5, color: CN.textDim)),
          if (ja && e.finglish.isNotEmpty) Text(e.finglish, textDirection: TextDirection.ltr, style: TextStyle(fontSize: 12.5, color: CN.textDim)),
          const SizedBox(height: 4),
          if (meaning.isNotEmpty)
            e.meaning.isNotEmpty && ja
                ? slangLabel(e.meaningRuby.isNotEmpty ? e.meaningRuby : e.meaning, size: 13.5)
                : Text(meaning, maxLines: 3, overflow: TextOverflow.ellipsis, textDirection: e.meaning.isNotEmpty && ja ? TextDirection.ltr : TextDirection.rtl, style: TextStyle(fontSize: 13.5, height: 1.6, color: CN.text)),
          if (eq != null && !eq.none && eq.text.isNotEmpty) ...[
            const SizedBox(height: 6),
            Row(children: [
              Icon(Icons.compare_arrows_rounded, size: 16, color: CN.textDim),
              const SizedBox(width: 6),
              Flexible(
                child: ja
                    ? Text(eq.text, textDirection: TextDirection.ltr, style: JaText.style(size: 13.5, color: CN.textDim))
                    : Text(eq.text, textDirection: TextDirection.rtl, style: TextStyle(fontSize: 13.5, color: CN.textDim)),
              ),
            ]),
          ],
        ]),
      ),
    );
  }
}
