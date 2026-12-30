import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../audio/widgets/voice_picker.dart';
import '../../app/theme.dart';
import '../../core/models/models.dart';
import '../../core/services.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import '../translation_details/result_view.dart';
import '../translator/translator_controller.dart';
import '../translator/translator_screen.dart';

/// Manga & Fiction mode: same pipeline with mode "manga", speaker-aware display.
class MangaScreen extends StatelessWidget {
  const MangaScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Hero(
              tag: 'feature-manga',
              child: Icon(Icons.auto_stories_rounded, color: CN.primary, size: 22),
            ),
            const SizedBox(width: 8),
            const Flexible(child: Text('مانگا و داستان', maxLines: 1, overflow: TextOverflow.ellipsis)),
          ],
        ),
        actions: const [VoiceMenuButton(), NetIndicator(compact: true)],
      ),
      body: TranslatorBody(
        controller: TranslatorController.manga,
        hint: 'دیالوگ‌ها را خط به خط بنویسید. مثال:\nナルト：俺は火影になる！\nサクラ「バカじゃないの？」',
        intro: GoldNote(
          title: 'حالت مانگا و داستان',
          text:
              'لحن هر شخصیت، ضمیرها (俺/僕/私/あたし…)، پسوندهای نام (さん، くん، ちゃん، 先輩…)، '
              'تک‌گویی درونی، صداها و فحش‌ها بی‌سانسور و با همان شدت حفظ می‌شوند. هر خط را با «نام: دیالوگ» یا «نام「…」» بنویسید تا گوینده‌ها جدا نمایش داده شوند.',
          icon: Icons.theater_comedy_outlined,
        ),
        resultBuilder: (context, r, id) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MangaDialogueView(result: r),
            SizedBox(height: 12),
            TranslationResultView(result: r, historyId: id, showOpenDetails: false),
          ],
        ),
      ),
    );
  }
}

enum LineKind { dialogue, narration, monologue, sfx }

class DialogueLine {
  DialogueLine({this.speaker, required this.text, required this.kind});
  final String? speaker;
  final String text;
  final LineKind kind;
}

final _colon = RegExp(r'^\s*([^:：「『（(\s][^:：「『]{0,18}?)\s*[:：]\s*(.+)$');
final _quote = RegExp(r'^\s*([^「『（(\s][^「『]{0,18}?)\s*([「『].*)$');
final _sfx = RegExp(r'^[\u30A0-\u30FFー゛゜ッ！!？?～〜…・\s]{1,14}$');

/// Parses one script line into speaker + text + kind. Exposed for tests.
DialogueLine parseDialogueLine(String raw) {
  final line = raw.trim();
  final m1 = _colon.firstMatch(line);
  if (m1 != null) return DialogueLine(speaker: m1.group(1)!.trim(), text: m1.group(2)!.trim(), kind: LineKind.dialogue);
  final m2 = _quote.firstMatch(line);
  if (m2 != null) return DialogueLine(speaker: m2.group(1)!.trim(), text: m2.group(2)!.trim(), kind: LineKind.dialogue);
  if (line.startsWith('「') || line.startsWith('『')) return DialogueLine(text: line, kind: LineKind.dialogue);
  if ((line.startsWith('（') && line.endsWith('）')) || (line.startsWith('(') && line.endsWith(')'))) {
    return DialogueLine(text: line, kind: LineKind.monologue);
  }
  if (_sfx.hasMatch(line) && RegExp(r'[\u30A0-\u30FF]').hasMatch(line)) return DialogueLine(text: line, kind: LineKind.sfx);
  return DialogueLine(text: line, kind: LineKind.narration);
}

List<String> _lines(String t) => t.split(RegExp(r'\r?\n')).map((l) => l.trim()).where((l) => l.isNotEmpty).toList();

/// Speaker-aware rendering of a manga-mode result.
class MangaDialogueView extends StatelessWidget {
  const MangaDialogueView({super.key, required this.result});
  final TranslationResult result;

  static List<Color> get _palette => CN.spectrum ?? [CN.primary, CN.accent, CN.text];

  @override
  Widget build(BuildContext context) {
    final jaLines = _lines(result.japanese);
    final faLines = _lines(result.persian);
    final parsed = jaLines.map(parseDialogueLine).toList();
    final aligned = jaLines.length == faLines.length;
    final speakers = <String>[];
    for (final p in parsed) {
      if (p.speaker != null && !speakers.contains(p.speaker)) speakers.add(p.speaker!);
    }
    final glossary = detectHonorifics(result.japanese);

    return CollapsibleSection(
      title: 'نمای دیالوگ',
      subtitle: speakers.isEmpty ? 'گوینده‌ای مشخص نشد' : 'گوینده‌ها: ${speakers.join('، ')}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (glossary.isNotEmpty) ...[
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final g in glossary)
                  ActionChip(
                    avatar: Icon(Icons.workspace_premium_outlined, size: 16, color: CN.accent),
                    label: Text('${g.term} · ${g.romaji}', style: const TextStyle(fontSize: 12.5)),
                    side: BorderSide(color: CN.accent.withValues(alpha: 0.4)),
                    onPressed: () {
                      Haptics.tap();
                      showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
                        showDragHandle: true,
                        builder: (_) => Padding(
                          padding: EdgeInsets.fromLTRB(20, 0, 20, sheetBottomInset(context, extra: 24)),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              JaText(g.term, size: 34, weight: FontWeight.w700),
                              Directionality(
                                textDirection: TextDirection.ltr,
                                child: Text(g.romaji, style: RomajiText.style(17)),
                              ),
                              const SizedBox(height: 12),
                              GoldNote(text: g.explanationFa, icon: Icons.menu_book_outlined),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          if (!aligned && faLines.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                'تعداد خط‌های ترجمه با متن یکی نیست؛ ترجمه‌ی کامل در بخش C آمده است.',
                style: TextStyle(fontSize: 12, color: CN.textFaint),
              ),
            ),
          for (var i = 0; i < parsed.length; i++)
            _bubble(
              parsed[i],
              aligned ? faLines[i] : null,
              parsed[i].speaker == null ? -1 : speakers.indexOf(parsed[i].speaker!),
            ).stagger(i, stepMs: 45),
        ],
      ),
    );
  }

  Widget _bubble(DialogueLine l, String? fa, int speakerIdx) {
    final faText = fa == null ? null : (parseDialogueLine(fa).speaker != null ? parseDialogueLine(fa).text : fa);
    switch (l.kind) {
      case LineKind.sfx:
        return Center(
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 6),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              border: Border.all(color: CN.accent.withValues(alpha: 0.6), width: 1.5),
              borderRadius: BorderRadius.circular(30),
            ),
            child: Column(
              children: [
                Text(
                  l.text,
                  textDirection: TextDirection.ltr,
                  style: JaText.style(size: 20, weight: FontWeight.w700, color: CN.accent),
                ),
                SizedBox(width: 160, child: RomajiText(l.text, size: 12, showLegend: false)),
                if (faText != null) Text('صدا: $faText', style: TextStyle(fontSize: 12, color: CN.textDim)),
              ],
            ),
          ).animate(onPlay: (c) => loopFew(c, reverse: true)).scaleXY(begin: 1, end: 1.04, duration: 900.ms).isolated(),
        );
      case LineKind.narration:
      case LineKind.monologue:
        return Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: CN.bg.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(12),
            border: Border(
              right: BorderSide(color: CN.text.withValues(alpha: l.kind == LineKind.monologue ? 0.5 : 0.15), width: 3),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l.kind == LineKind.monologue ? 'تک‌گویی درونی' : 'روایت', style: TextStyle(fontSize: 11, color: CN.textFaint)),
              JaWithRomaji(l.text, jaSize: 16, romajiSize: 13),
              if (faText != null) FaText(faText, size: 14.5, color: CN.textDim),
            ],
          ),
        );
      case LineKind.dialogue:
        final color = speakerIdx < 0 ? CN.textDim : _palette[speakerIdx % _palette.length];
        final start = speakerIdx <= 0 || speakerIdx.isEven;
        return Align(
          alignment: start ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd,
          child: FractionallySizedBox(
            widthFactor: 0.92,
            child: Container(
              margin: const EdgeInsets.symmetric(vertical: 6),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.07),
                borderRadius: BorderRadiusDirectional.only(
                  topStart: const Radius.circular(18),
                  topEnd: const Radius.circular(18),
                  bottomStart: Radius.circular(start ? 4 : 18),
                  bottomEnd: Radius.circular(start ? 18 : 4),
                ),
                border: Border.all(color: color.withValues(alpha: 0.35)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (l.speaker != null)
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 12,
                          backgroundColor: color.withValues(alpha: 0.2),
                          child: Text(l.speaker!.characters.first, style: JaText.style(size: 12, color: color)),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          l.speaker!,
                          style: JaText.style(size: 13, weight: FontWeight.w700, color: color),
                        ),
                      ],
                    ),
                  const SizedBox(height: 4),
                  JaWithRomaji(l.text, jaSize: 17, romajiSize: 13.5),
                  if (faText != null) ...[const SizedBox(height: 4), FaText(faText, size: 15)],
                ],
              ),
            ),
          ),
        );
    }
  }
}

class HonorificInfo {
  const HonorificInfo(this.term, this.romaji, this.explanationFa);
  final String term;
  final String romaji;
  final String explanationFa;
}

const honorificGlossary = <HonorificInfo>[
  HonorificInfo('さん', 'san', 'احترام عمومی و خنثی؛ برای هر سن و جنسیت. معادل دقیقی در فارسی ندارد؛ گاهی «آقا/خانم» و گاهی بی‌معادل.'),
  HonorificInfo('くん', 'kun', 'معمولاً برای پسرها، هم‌سن‌ها یا زیردست‌ها؛ صمیمی و کمی از موضع بالا.'),
  HonorificInfo(
    'ちゃん',
    'chan',
    'محبت‌آمیز و خودمانی؛ برای کودکان، دوستان نزدیک، دختران یا حیوانات. با بزرگ‌تر به‌کار رود می‌تواند بی‌ادبانه یا شوخی باشد.',
  ),
  HonorificInfo('様', 'sama', 'بسیار محترمانه؛ برای مشتری، ارباب، خدایان یا معشوق ستایش‌شده. گاهی هم با طعنه.'),
  HonorificInfo('先輩', 'senpai', 'هم‌مدرسه‌ای یا همکار ارشد. رابطه‌ی ارشد/تازه‌کار را نشان می‌دهد و معمولاً بی‌ترجمه می‌ماند.'),
  HonorificInfo('後輩', 'kōhai', 'هم‌مدرسه‌ای یا همکار کوچک‌تر و تازه‌کار (مقابل senpai).'),
  HonorificInfo('先生', 'sensei', 'معلم، پزشک، نویسنده، هنرمند یا استادِ هر فن؛ نشانه‌ی احترام به دانش.'),
  HonorificInfo('兄貴', 'aniki', '«داداش» زمخت و مردانه؛ برای برادر بزرگ‌تر یا رئیس در گروه‌های خلافکار/لات.'),
  HonorificInfo('お兄さん', 'onii-san', 'برادر بزرگ‌تر، یا خطاب مؤدبانه به مرد جوان.'),
  HonorificInfo('お兄ちゃん', 'onii-chan', 'برادر بزرگ‌تر با لحن کودکانه و صمیمی.'),
  HonorificInfo('お姉さん', 'onee-san', 'خواهر بزرگ‌تر، یا خطاب مؤدبانه به زن جوان.'),
  HonorificInfo('お姉ちゃん', 'onee-chan', 'خواهر بزرگ‌تر با لحن کودکانه و صمیمی.'),
  HonorificInfo('殿', 'dono', 'رسمی و قدیمی؛ در متون تاریخی یا اداری.'),
  HonorificInfo('俺', 'ore', '«من» مردانه، خودمانی و گاهی زمخت یا مغرور.'),
  HonorificInfo('僕', 'boku', '«من» مردانه‌ی نرم‌تر؛ پسرانه، مؤدب یا خجالتی.'),
  HonorificInfo('あたし', 'atashi', '«من» زنانه و خودمانی.'),
  HonorificInfo('わし', 'washi', '«من» پیرمردانه یا گویشی.'),
  HonorificInfo('拙者', 'sessha', '«من» فروتنانه‌ی قدیمی؛ کلیشه‌ی سامورایی/نینجا.'),
  HonorificInfo('お前', 'omae', '«تو» خودمانی یا زمخت؛ بسته به رابطه می‌تواند صمیمی یا تحقیرآمیز باشد.'),
  HonorificInfo('てめえ', 'temee', '«تو» توهین‌آمیز و پرخاشگرانه.'),
  HonorificInfo('貴様', 'kisama', '«تو» بسیار توهین‌آمیز در زبان امروز (در گذشته محترمانه بود).'),
  HonorificInfo('あなた', 'anata', '«شما/تو»؛ بین زن و شوهر گاهی به معنای «عزیزم».'),
  HonorificInfo('君', 'kimi / kun', 'تنها: «تو» صمیمی یا از موضع بالا (kimi). بعد از نام: همان پسوند kun.'),
];

List<HonorificInfo> detectHonorifics(String japanese) {
  // Remove common words that merely contain a suffix's characters (たくさん is not "san").
  var t = japanese;
  for (final w in const ['たくさん', '沢山', '様子', '様々', '同様', '模様', '仕様', '様式', '殿堂', '御殿', '宮殿', '君主', '僕ら']) {
    t = t.replaceAll(w, w == '僕ら' ? '僕' : '');
  }
  return [
    for (final h in honorificGlossary)
      if (t.contains(h.term)) h,
  ];
}
