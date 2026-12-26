import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../app/theme.dart';
import '../../audio/widgets/voice_picker.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import '../../romaji/kana_hepburn.dart';
import '../dictionary/dict_db.dart';
import '../dictionary/dict_widgets.dart';
import '../dictionary/entry_detail_screen.dart';
import '../dictionary/user_store.dart';
import 'kana_data.dart';
import 'pronounce.dart';
import 'stroke_practice_screen.dart';
import 'stroke_widgets.dart';
import '../readings/mecari/mecari_models.dart';
import '../readings/mecari/mecari_widgets.dart';

/// Big glyph, animated stroke order, and (for kanji) meanings, readings, components and words.
class CharacterDetailScreen extends StatelessWidget {
  const CharacterDetailScreen({super.key, required this.character});
  final String character;

  @override
  Widget build(BuildContext context) {
    final kana = isKana(character);
    return Scaffold(
      appBar: AppBar(title: Text(kana ? 'حرف $character' : 'کانجی $character'), actions: const [VoiceMenuButton()]),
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
              backgroundColor: CN.primary,
              foregroundColor: CN.text,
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

    final firstReading = kanji == null ? null : kanjiSpeakText(kanji.kunyomi, kanji.onyomi);
    return ListView(
      padding: cnPagePadding(context, extra: 88), // room for the FAB
      children: [
        _AutoplayOnce(
          text: isK ? firstReading : kanaSound(character).speak,
          clipId: isK ? null : kanaSound(character).clipId,
        ),
        // big glyph + summary
        Container(
          padding: const EdgeInsets.all(18),
          decoration: CN.card(glow: CN.primary, radius: 26),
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
                    if (!isK) KanaSoundRow(kana: character, big: true),
                    if (isK)
                      Row(
                        key: const Key('kanji-sound'),
                        children: [
                          PronounceButton(key: Key('kanji-detail-play-$character'), text: firstReading ?? '', size: 44),
                          const SizedBox(width: 8),
                          Expanded(
                            child: firstReading == null
                                ? Text(noReadingHintFa, style: TextStyle(fontSize: 12, color: CN.textDim))
                                : Text(
                                    '$firstReading  ${readingToHepburn(firstReading) ?? ''}',
                                    textDirection: TextDirection.ltr,
                                    textAlign: TextAlign.start,
                                    style: JaText.style(size: 16, weight: FontWeight.w700),
                                  ),
                          ),
                        ],
                      ),
                    if (kanji != null && (kanji.meaningsFa.isNotEmpty || kanji.meanings.isNotEmpty))
                      KanjiMeanings(kanji, compact: true, maxFa: 3),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (templates.every((t) => t != null))
                          TagChip('${faDigits(templates.fold<int>(0, (a, t) => a + t!.strokes.length))} خط', color: CN.text),
                        if (kanji?.jlpt != null) TagChip(jlptLabel(kanji!.jlpt!), color: CN.primary),
                        if (kanji?.grade != null)
                          TagChip(kanji!.grade! <= 6 ? 'کلاس ${faDigits(kanji.grade!)} دبستان ژاپن' : 'دبیرستان ژاپن', color: CN.textDim),
                        if (kanji?.freq != null) TagChip('رتبهٔ ${faDigits(kanji!.freq!)} در کاربرد', color: CN.accent),
                        if (best != null)
                          TagChip(
                            'بهترین امتیاز ${faDigits(best)}',
                            color: best >= 80 ? CN.accent : CN.textDim,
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
              Text('عدد: ترتیب خط، نقطهٔ قرمز: شروع، فلش طلایی: جهت کشیدن', style: TextStyle(fontSize: 11.5, color: CN.textDim)),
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
    Widget readingChip(String r, {required bool on}) => InkWell(
      key: Key('reading-${on ? 'on' : 'kun'}-$r'),
      borderRadius: BorderRadius.circular(12),
      onTap: () => playJapanese(context, speakableReading(r)),
      child: Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: (on ? CN.primary : CN.accent).withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: (on ? CN.primary : CN.accent).withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.volume_up_rounded, size: 18, color: CN.audio),
          const SizedBox(width: 6),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(r, style: JaText.style(size: 16, weight: FontWeight.w600)),
              Text(ro(r), textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
              if (romajiToPersian(ro(r)).isNotEmpty)
                Text(romajiToPersian(ro(r)), style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: CN.accentText)),
            ],
          ),
        ],
      ),
    ),
    );
    final words = db.wordsForKanji(k.literal);
    final examples = words.where((w) => w.kanji != null && w.kana.isNotEmpty).take(3).toList();
    return [
      const SizedBox(height: 12),
      CollapsibleSection(
        title: 'معنی و خوانش‌ها',
        accent: CN.accent,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              k.meaningsFa.isEmpty ? 'معنی (KANJIDIC2، انگلیسی)' : 'معنی (فارسی؛ انگلیسی KANJIDIC2 زیر آن)',
              style: TextStyle(fontSize: 12, color: CN.textDim),
            ),
            const SizedBox(height: 4),
            KanjiMeanings(k),
            const SizedBox(height: 12),
            Text('روی هر خوانش بزنید تا تلفظش را بشنوید.', style: TextStyle(fontSize: 12, color: CN.accentText)),
            const SizedBox(height: 8),
            Text('خوانش چینی‌تبار (اون‌یومی)، با کاتاکانا', style: TextStyle(fontSize: 12, color: CN.textDim)),
            const SizedBox(height: 6),
            k.onyomi.isEmpty
                ? Text('—', style: TextStyle(color: CN.textDim))
                : Wrap(spacing: 8, runSpacing: 8, children: [for (final r in k.onyomi) readingChip(r, on: true)]),
            const SizedBox(height: 12),
            Text('خوانش ژاپنی (کون‌یومی)؛ بخشِ بعد از نقطه با هیراگانا نوشته می‌شود', style: TextStyle(fontSize: 12, color: CN.textDim)),
            const SizedBox(height: 6),
            k.kunyomi.isEmpty
                ? Text('—', style: TextStyle(color: CN.textDim))
                : Wrap(spacing: 8, runSpacing: 8, children: [for (final r in k.kunyomi) readingChip(r, on: false)]),
          ],
        ),
      ).stagger(i++),
      if (examples.isNotEmpty) ...[
        const SizedBox(height: 12),
        CollapsibleSection(
          key: const Key('kanji-examples'),
          title: 'واژه‌های نمونه با تلفظ',
          accent: CN.audio,
          child: Column(
            children: [
              for (final w in examples) _ExampleWord(entry: w, persian: user.persianGloss(w.id), pitch: db.mecariPitch(w.id)),
              if (examples.any((w) => db.mecariPitch(w.id) != null))
                Align(alignment: AlignmentDirectional.centerStart, child: Text(kMecariCreditFa, style: TextStyle(fontSize: 11, color: CN.textFaint))),
            ],
          ),
        ).stagger(i++),
      ],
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
                  backgroundColor: CN.bg.withValues(alpha: 0.5),
                  side: BorderSide(color: c.radical != null ? CN.primary.withValues(alpha: 0.5) : CN.line),
                  label: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(c.element, style: JaText.style(size: 20, weight: FontWeight.w700)),
                      if (c.position != null) ...[
                        const SizedBox(width: 6),
                        Text(_posFa[c.position] ?? c.position!, style: TextStyle(fontSize: 11.5, color: CN.textDim)),
                      ],
                      if (c.radical != null) ...[
                        const SizedBox(width: 6),
                        Text('ریشه', style: TextStyle(fontSize: 11.5, color: CN.primaryText)),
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
        style: TextStyle(fontSize: 11, color: CN.textFaint),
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

/// Plays the character once when its page opens (if «پخش خودکار تلفظ» is on).
class _AutoplayOnce extends StatefulWidget {
  const _AutoplayOnce({required this.text, this.clipId});
  final String? text;
  final String? clipId;
  @override
  State<_AutoplayOnce> createState() => _AutoplayOnceState();
}

class _AutoplayOnceState extends State<_AutoplayOnce> {
  @override
  void initState() {
    super.initState();
    final t = widget.text;
    if (t != null && t.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) autoplayJapanese(context, t, clipId: widget.clipId);
      });
    }
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// An example word from JMdict: headword, its dictionary reading (kana, romaji, Persian letters), meaning, play.
class _ExampleWord extends StatelessWidget {
  const _ExampleWord({required this.entry, this.persian, this.pitch});
  final EntrySummary entry;
  final String? persian;

  /// Google Mecari (kana, nucleus) when it agreed with the JMdict reading; else the plain reading is shown.
  final (String, int)? pitch;
  @override
  Widget build(BuildContext context) {
    final ro = entry.romaji ?? readingToHepburn(entry.kana) ?? '';
    final fa = romajiToPersian(ro);
    return InkWell(
      key: Key('example-${entry.id}'),
      onTap: () => Navigator.of(context).push(cnRoute(EntryDetailScreen(entryId: entry.id))),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            PronounceButton(key: Key('example-play-${entry.id}'), text: entry.kana, size: 38),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(entry.headword, style: JaText.style(size: 20, weight: FontWeight.w700)),
                      if (pitch != null && pitch!.$1 == entry.kana)
                        ValueListenableBuilder<bool>(
                          valueListenable: MecariPrefs.pitch,
                          builder: (context, on, _) => on
                              ? Directionality(
                                  key: Key('example-pitch-${entry.id}'),
                                  textDirection: TextDirection.ltr,
                                  child: PitchPhrase(AccentPhrase(0, entry.headword.length, entry.kana, pitch!.$2), size: 15),
                                )
                              : Text(entry.kana, style: JaText.style(size: 15, color: CN.textDim)),
                        )
                      else
                        Text(entry.kana, style: JaText.style(size: 15, color: CN.textDim)),
                    ],
                  ),
                  Text(fa.isEmpty ? ro : '$ro  ·  $fa', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: CN.accentText)),
                  Text(persian ?? entry.gloss, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: CN.textDim)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
