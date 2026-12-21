import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../app/theme.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import '../../romaji/kana_hepburn.dart';
import '../dictionary/dict_db.dart';
import '../dictionary/dict_widgets.dart';
import '../dictionary/entry_detail_screen.dart';
import '../dictionary/user_store.dart';
import 'kana_data.dart';
import 'stroke_practice_screen.dart';
import 'stroke_widgets.dart';

/// Big glyph, animated stroke order, and (for kanji) meanings, readings, components and words.
class CharacterDetailScreen extends StatelessWidget {
  const CharacterDetailScreen({super.key, required this.character});
  final String character;

  @override
  Widget build(BuildContext context) {
    final kana = isKana(character);
    return Scaffold(
      appBar: AppBar(title: Text(kana ? 'حرف $character' : 'کانجی $character')),
      // The practice button sits in the body, above the system bar and (inside a tab) the floating
      // nav bar: the Scaffold's own FAB slot only clears the system bar, so there a tap on it could
      // land on the nav bar instead.
      body: Stack(
        children: [
          Positioned.fill(
            child: DictGate(
              builder: (context, db, user) => _Body(character: character, db: db, user: user),
            ),
          ),
          PositionedDirectional(
            end: 16,
            bottom: cnBottomInset(context, extra: 16),
            child: FloatingActionButton.extended(
              backgroundColor: CN.crimson,
              foregroundColor: CN.pearl,
              onPressed: () => Navigator.of(context).push(cnRoute(StrokePracticeScreen(character: character))),
              icon: const Icon(Icons.draw_rounded),
              label: const Text('تمرین با انگشت', style: TextStyle(fontWeight: FontWeight.w800)),
            ).animate().scale(delay: 500.ms, duration: 420.ms, curve: Curves.easeOutBack),
          ),
        ],
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.character, required this.db, required this.user});
  final String character;
  final DictDb db;
  final UserStore user;

  @override
  Widget build(BuildContext context) {
    final chars = character.runes.map(String.fromCharCode).toList();
    final isK = chars.length == 1 && isKanji(chars.first.runes.first);
    final kanji = isK ? db.kanji(character) : null;
    final templates = [for (final c in chars) StrokeTemplate.of(c)];
    final best = user.bestScore(character);
    var i = 0;
    final width = MediaQuery.of(context).size.width;
    final playerSize = chars.length == 1 ? (width - 64).clamp(200.0, 340.0) : ((width - 64) / chars.length).clamp(130.0, 200.0);

    return ListView(
      padding: cnPagePadding(context, extra: 88), // room for the FAB
      children: [
        // big glyph + summary
        Container(
          padding: const EdgeInsets.all(18),
          decoration: CN.card(glow: CN.crimson, radius: 26),
          child: Row(
            children: [
              Hero(
                tag: 'glyph-$character',
                child: Material(
                  type: MaterialType.transparency,
                  child: Text(
                    character,
                    style: JaText.style(size: chars.length > 1 ? 64 : 92, weight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!isK)
                      Text(kanaRomaji(character), style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: 1)),
                    if (kanji != null && (kanji.meaningsFa.isNotEmpty || kanji.meanings.isNotEmpty))
                      KanjiMeanings(kanji, compact: true, maxFa: 3),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (templates.every((t) => t != null))
                          TagChip('${faDigits(templates.fold<int>(0, (a, t) => a + t!.strokes.length))} خط', color: CN.pearl),
                        if (kanji?.jlpt != null) TagChip(jlptLabel(kanji!.jlpt!), color: CN.crimson),
                        if (kanji?.grade != null)
                          TagChip(kanji!.grade! <= 6 ? 'کلاس ${faDigits(kanji.grade!)} دبستان ژاپن' : 'دبیرستان ژاپن', color: CN.pearlDim),
                        if (kanji?.freq != null) TagChip('رتبهٔ ${faDigits(kanji!.freq!)} در کاربرد', color: CN.gold),
                        if (best != null)
                          TagChip(
                            'بهترین امتیاز ${faDigits(best)}',
                            color: best >= 80 ? CN.gold : CN.pearlDim,
                            icon: Icons.emoji_events_rounded,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ).stagger(i++),
        const SizedBox(height: 16),

        // stroke order
        Container(
          padding: const EdgeInsets.all(14),
          decoration: CN.card(),
          child: Column(
            children: [
              const Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text('ترتیب خطوط', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
              const SizedBox(height: 10),
              if (templates.any((t) => t == null))
                const WarnNote(text: 'دادهٔ ترتیب خطوط این نویسه در KanjiVG نیست؛ چیزی حدس زده نمی‌شود.')
              else
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [for (final t in templates) StrokeOrderPlayer(template: t!, size: playerSize, showControls: true)],
                  ),
                ),
              const SizedBox(height: 8),
              Text('عدد: ترتیب خط، نقطهٔ قرمز: شروع، فلش طلایی: جهت کشیدن', style: TextStyle(fontSize: 11.5, color: CN.pearlDim)),
            ],
          ),
        ).stagger(i++),
        if (!isK && kanaTipFa(character) != null) ...[const SizedBox(height: 12), GoldNote(text: kanaTipFa(character)!).stagger(i++)],
        if (kanji != null) ..._kanjiSections(context, kanji, i),
        if (!isK) ..._kanaWords(context, i),
      ],
    );
  }

  List<Widget> _kanjiSections(BuildContext context, KanjiInfo k, int start) {
    var i = start;
    String ro(String kana) => readingToHepburn(kana.replaceAll('.', '').replaceAll('-', '')) ?? '';
    Widget readingChip(String r, {required bool on}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: (on ? CN.crimson : CN.gold).withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: (on ? CN.crimson : CN.gold).withValues(alpha: 0.3)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(r, style: JaText.style(size: 16, weight: FontWeight.w600)),
          Text(ro(r), style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
        ],
      ),
    );
    final words = db.wordsForKanji(k.literal);
    return [
      const SizedBox(height: 12),
      CollapsibleSection(
        title: 'معنی و خوانش‌ها',
        accent: CN.gold,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              k.meaningsFa.isEmpty ? 'معنی (KANJIDIC2، انگلیسی)' : 'معنی (فارسی؛ انگلیسی KANJIDIC2 زیر آن)',
              style: TextStyle(fontSize: 12, color: CN.pearlDim),
            ),
            const SizedBox(height: 4),
            KanjiMeanings(k),
            const SizedBox(height: 12),
            Text('خوانش چینی‌تبار (اون‌یومی)، با کاتاکانا', style: TextStyle(fontSize: 12, color: CN.pearlDim)),
            const SizedBox(height: 6),
            k.onyomi.isEmpty
                ? Text('—', style: TextStyle(color: CN.pearlDim))
                : Wrap(spacing: 8, runSpacing: 8, children: [for (final r in k.onyomi) readingChip(r, on: true)]),
            const SizedBox(height: 12),
            Text('خوانش ژاپنی (کون‌یومی)؛ بخشِ بعد از نقطه با هیراگانا نوشته می‌شود', style: TextStyle(fontSize: 12, color: CN.pearlDim)),
            const SizedBox(height: 6),
            k.kunyomi.isEmpty
                ? Text('—', style: TextStyle(color: CN.pearlDim))
                : Wrap(spacing: 8, runSpacing: 8, children: [for (final r in k.kunyomi) readingChip(r, on: false)]),
          ],
        ),
      ).stagger(i++),
      if (k.components.isNotEmpty) ...[
        const SizedBox(height: 12),
        CollapsibleSection(
          title: 'اجزا (KanjiVG)',
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final c in k.components)
                ActionChip(
                  backgroundColor: CN.obsidian.withValues(alpha: 0.5),
                  side: BorderSide(color: c.radical != null ? CN.crimson.withValues(alpha: 0.5) : CN.line),
                  label: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(c.element, style: JaText.style(size: 20, weight: FontWeight.w700)),
                      if (c.position != null) ...[
                        const SizedBox(width: 6),
                        Text(_posFa[c.position] ?? c.position!, style: TextStyle(fontSize: 11.5, color: CN.pearlDim)),
                      ],
                      if (c.radical != null) ...[
                        const SizedBox(width: 6),
                        const Text('ریشه', style: TextStyle(fontSize: 11.5, color: CN.crimson)),
                      ],
                    ],
                  ),
                  onPressed: db.hasStrokes(c.element) && c.element != k.literal
                      ? () => Navigator.of(context).push(cnRoute(CharacterDetailScreen(character: c.element)))
                      : null,
                ),
            ],
          ),
        ).stagger(i++),
      ],
      if (words.isNotEmpty) ...[
        const SizedBox(height: 12),
        CollapsibleSection(
          title: 'واژه‌های رایج با این کانجی',
          child: Column(
            children: [
              for (var j = 0; j < words.length; j++)
                EntryTile(
                  entry: words[j],
                  index: j,
                  persian: user.persianGloss(words[j].id),
                  onTap: () => Navigator.of(context).push(cnRoute(EntryDetailScreen(entryId: words[j].id))),
                ),
            ],
          ),
        ).stagger(i++),
      ],
      const SizedBox(height: 10),
      Text(
        'منابع: KANJIDIC2 (EDRDG)، KanjiVG (CC BY-SA 3.0)؛ سطح آزمون JLPT از فهرست غیررسمی جاناتان والر',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 11, color: CN.pearlFaint),
      ),
    ];
  }

  List<Widget> _kanaWords(BuildContext context, int start) {
    final words = db
        .searchJapanese(toHiragana(character), limit: 30)
        .where((w) => w.common && w.kana.startsWith(toHiragana(character)))
        .take(6)
        .toList();
    if (words.isEmpty) return const [];
    return [
      const SizedBox(height: 12),
      CollapsibleSection(
        title: 'واژه‌های رایجی که با این حرف شروع می‌شوند',
        initiallyExpanded: false,
        child: Column(
          children: [
            for (var j = 0; j < words.length; j++)
              EntryTile(
                entry: words[j],
                index: j,
                onTap: () => Navigator.of(context).push(cnRoute(EntryDetailScreen(entryId: words[j].id))),
              ),
          ],
        ),
      ).stagger(start),
    ];
  }
}

const Map<String, String> _posFa = {
  'left': 'چپ',
  'right': 'راست',
  'top': 'بالا',
  'bottom': 'پایین',
  'kamae': 'قاب',
  'tare': 'آویز',
  'nyo': 'زیرین-چپ',
  'nyoc': 'زیرین',
  'tarec': 'آویز',
  'kamaec': 'قاب',
};
