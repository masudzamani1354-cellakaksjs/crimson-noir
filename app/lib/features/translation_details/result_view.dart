import 'package:flutter/material.dart';
import '../course/course_screens.dart' show CourseFromTranslation;
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/models/models.dart';
import '../../core/services.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import '../../romaji/romaji_engine.dart';
import 'analysis_controller.dart';
import 'copy_export.dart';
import '../readings/mecari/mecari_widgets.dart';
import '../study/study_entry.dart';
import '../study/dna_sheet.dart';
import '../study/learn_widgets.dart' show FlashcardToggle;
import '../../core/mode/app_side.dart';
import '../../core/widgets/ruby_label.dart';

/// One aligned pair of Japanese / Persian text (a chunk or a paragraph).
class AlignedPair {
  AlignedPair({
    required this.japanese,
    required this.persian,
    this.literal,
    this.notes = const [],
    this.failed = false,
    required this.index,
  });
  final int index;
  final String japanese;
  final String persian;
  final String? literal;
  final List<String> notes;
  final bool failed;
}

List<AlignedPair> alignedPairs(TranslationResult r) {
  final faJa = r.isFaToJa;
  if (r.chunks.isNotEmpty) {
    return [
      for (final c in r.chunks)
        AlignedPair(
          index: c.index,
          japanese: faJa ? (c.translationNatural ?? '') : c.source,
          persian: faJa ? c.source : (c.translationNatural ?? ''),
          literal: c.translationLiteral,
          notes: c.notesFa,
          failed: c.translationNatural == null || c.translationNatural!.trim().isEmpty,
        ),
    ];
  }
  return [AlignedPair(index: 0, japanese: r.japanese, persian: r.persian, literal: r.translationLiteral)];
}

Future<String> fullRomaji(String japanese) async {
  final paras = splitParagraphs(japanese);
  if (paras.isEmpty) return '';
  final rs = await Future.wait(paras.map(RomajiMemo.of));
  return rs.map((r) => r.romaji).join('\n\n');
}

/// Renders a translation result as sections A–F.
class TranslationResultView extends StatefulWidget {
  const TranslationResultView({super.key, required this.result, this.historyId, this.showOpenDetails = false, this.headerExtra});
  final TranslationResult result;
  final int? historyId;
  final bool showOpenDetails;
  final Widget? headerExtra;

  @override
  State<TranslationResultView> createState() => _TranslationResultViewState();
}

class _TranslationResultViewState extends State<TranslationResultView> {
  final _analysis = SentenceAnalysisController();
  final _eKey = GlobalKey();
  bool _eOpen = false;
  bool _fOpen = false;
  bool? _favorite;

  @override
  void initState() {
    super.initState();
    _loadFav();
  }

  @override
  void didUpdateWidget(covariant TranslationResultView old) {
    super.didUpdateWidget(old);
    if (old.historyId != widget.historyId) _loadFav();
  }

  Future<void> _loadFav() async {
    final id = widget.historyId;
    if (id == null) return;
    final e = await AppServices.I.db.historyById(id);
    if (mounted) setState(() => _favorite = e?.favorite ?? false);
  }

  Future<void> _toggleFav() async {
    final id = widget.historyId;
    if (id == null) return;
    final v = !(_favorite ?? false);
    Haptics.medium();
    await AppServices.I.db.setFavorite(id, v);
    if (!mounted) return;
    setState(() => _favorite = v);
    showCnSnack(
      context,
      v ? tr('به علاقه‌مندی‌ها اضافه شد', 'お気に入りに追加しました') : tr('از علاقه‌مندی‌ها حذف شد', 'お気に入りから外しました'),
      icon: v ? Icons.favorite_rounded : Icons.favorite_border_rounded,
      color: CN.primary,
    );
  }

  void _pickSentence(String sentence, String paragraph) {
    Haptics.tap();
    _analysis.analyze(sentence, context: paragraph == sentence ? null : paragraph);
    setState(() {
      _eOpen = true;
      _fOpen = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _eKey.currentContext;
      if (c != null) Scrollable.ensureVisible(c, duration: CN.slow, curve: Curves.easeInOutCubic, alignment: 0.05);
    });
  }

  @override
  void dispose() {
    _analysis.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.result;
    final pairs = alignedPairs(r);
    final japanese = r.japanese;
    final sourceIsJa = !r.isFaToJa;
    var i = 0;

    final cards = <Widget>[
      _header(r),
      CopyActionsBar(result: r),
      CourseFromTranslation(japanese: r.japanese, persian: r.persian),
      if (_hasNotices(r)) _notices(r),
      // A — original
      CollapsibleSection(
        letter: 'A',
        title: tr('متن اصلی', '元の文'),
        subtitle: sourceIsJa ? tr('ژاپنی، بدون تغییر', '日本語（そのまま）') : tr('فارسی، بدون تغییر', 'ペルシア語（そのまま）'),
        initiallyExpanded: false,
        actions: [CopyButton(text: r.sourceText, label: tr('متن اصلی', '元の文'), compact: true)],
        child: sourceIsJa ? JaText(r.sourceText, size: 17) : FaText(r.sourceText),
      ),
      // B + D — Japanese with romaji directly underneath
      CollapsibleSection(
        letter: 'B',
        title: tr('متن ژاپنی و روماجی', '日本語とローマ字'),
        subtitle: r.isFaToJa ? tr('ژاپنیِ ساخته‌شده؛ روماجی روی دستگاه محاسبه می‌شود', '作られた日本語。ローマ字は端末《たんまつ》で計算します') : tr('روماجی (هپبرن) زیر هر بند', '各段落の下にローマ字（ヘボン式）'),
        actions: [
          DnaButton(japanese, key: const Key('result-dna-ja'), size: 32),
          CopyButton(text: japanese, label: tr('ژاپنی', '日本語'), compact: true),
          _RomajiCopy(japanese: japanese),
        ],
        child: japanese.trim().isEmpty
            ? Text(tr('متن ژاپنی در پاسخ نیامد.', '返事に日本語の文がありませんでした。'), style: TextStyle(color: CN.textDim))
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (k, p) in splitParagraphs(japanese).indexed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: InkReveal(
                        delay: Duration(milliseconds: 150 + 120 * k.clamp(0, 6)),
                        direction: TextDirection.ltr,
                        child: JaWithRomaji(p),
                      ),
                    ),
                ],
              ),
      ),
      // Furigana + pitch accent of the Japanese text (Google Mecari, on-device)
      if (japanese.trim().isNotEmpty)
        CollapsibleSection(
          key: const Key('section-mecari'),
          title: tr('فوریگانا و آکسان', 'ふりがなとアクセント'),
          subtitle: tr('خوانش کانجی‌ها و الگوی زیر و بمی (Mecari، روی گوشی)', '漢字の読みと音の高さ（Mecari・端末《たんまつ》で）'),
          child: MecariTextView(japanese),
        ),
      // C — Persian
      CollapsibleSection(
        letter: 'C',
        title: r.isFaToJa ? tr('معنی فارسی (متن مبدأ)', 'ペルシア語の意味（元の文）') : tr('ترجمه‌ی فارسی', 'ペルシア語訳'),
        actions: [
          DnaButton(r.isFaToJa ? r.sourceText : (r.translationNatural ?? ''), key: const Key('result-dna-fa'), size: 32),
          CopyButton(text: r.isFaToJa ? r.sourceText : (r.translationNatural ?? ''), label: tr('ترجمه', '訳'), compact: true),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _label(tr('ترجمه‌ی روان', '自然な訳'), CN.primary),
            InkReveal(
              key: const Key('translation-reveal'),
              delay: const Duration(milliseconds: 250),
              direction: TextDirection.rtl,
              child: FaText(r.isFaToJa ? r.sourceText : (r.translationNatural ?? '—'), size: 17),
            ),
            if (r.translationLiteral != null && r.translationLiteral!.trim().isNotEmpty) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: _label(tr('ترجمه‌ی تحت‌اللفظی', '直訳'), CN.accent)),
                  CopyButton(text: r.translationLiteral!, label: tr('تحت‌اللفظی', '直訳'), compact: true),
                ],
              ),
              FaText(r.translationLiteral!, size: 15, color: CN.text.withValues(alpha: 0.85)),
            ],
          ],
        ),
      ),
      // D — paragraph by paragraph (tap a sentence)
      CollapsibleSection(
        letter: 'D',
        title: tr('بند به بند', '段落ごと'),
        subtitle: tr('برای تحلیل واژه‌به‌واژه، روی یک جمله‌ی ژاپنی بزنید', '単語ごとに見るには、日本語の文をタップしてください'),
        initiallyExpanded: pairs.length > 1 || sourceIsJa,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final p in pairs) _pairTile(p)]),
      ),
      // E — word by word
      KeyedSubtree(
        key: _eKey,
        child: CollapsibleSection(
          letter: 'E',
          title: tr('تحلیل واژه‌به‌واژه', '単語ごとの説明'),
          subtitle: tr('با لمس یک جمله، فقط همان جمله تحلیل می‌شود', 'タップした文だけを説明します'),
          expanded: _eOpen,
          onToggle: (v) => setState(() => _eOpen = v),
          child: ListenableBuilder(listenable: _analysis, builder: (context, _) => _wordSection(japanese)),
        ),
      ),
      // F — alternatives
      CollapsibleSection(
        letter: 'F',
        title: tr('جایگزین‌ها و سبک‌ها', '言いかえと話し方'),
        subtitle: tr('رسمی، خودمانی، ادبی، عامیانه و …', 'ていねい・くだけた・文学的・俗語《ぞくご》など'),
        accent: CN.accent,
        expanded: _fOpen,
        onToggle: (v) => setState(() => _fOpen = v),
        child: ListenableBuilder(listenable: _analysis, builder: (context, _) => _altSection()),
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [for (final c in cards) Padding(padding: const EdgeInsets.only(bottom: 12), child: c.stagger(i++))],
    );
  }

  Widget _label(String t, Color c) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Text(
      t,
      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c),
    ),
  );

  Widget _header(TranslationResult r) {
    final dirLabel = r.isFaToJa ? tr('فارسی → ژاپنی', 'ペルシア語 → 日本語') : tr('ژاپنی → فارسی', '日本語 → ペルシア語');
    return Row(
      children: [
        Expanded(
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              TagChip(dirLabel, color: CN.primary, icon: Icons.swap_horiz_rounded),
              if (r.direction == 'auto' || r.detected != null) TagChip(tr('تشخیص: ${r.detected == 'fa' ? 'فارسی' : 'ژاپنی'}', '判定：${r.detected == 'fa' ? 'ペルシア語' : '日本語'}')),
              if (r.chunks.length > 1) TagChip(tr('${faDigits(r.chunks.length)} بخش', '${r.chunks.length} 部分')),
              if (r.cached) TagChip(tr('از حافظه‌ی سرور', 'サーバーの記録から'), icon: Icons.bolt_rounded, color: CN.accent),
              if (r.modelsLabelFa != null) TagChip(tr('مدل: ${r.modelsLabelFa}', 'モデル：${r.modelsLabelFa}'), icon: Icons.memory_rounded, color: CN.accent),
              ?widget.headerExtra,
            ],
          ),
        ),
        if (widget.historyId != null)
          IconButton(
            tooltip: tr('علاقه‌مندی', 'お気に入り'),
            onPressed: _toggleFav,
            icon: AnimatedSwitcher(
              duration: CN.medium,
              transitionBuilder: (c, a) => ScaleTransition(
                scale: CurvedAnimation(parent: a, curve: Curves.elasticOut),
                child: c,
              ),
              child: Icon(
                (_favorite ?? false) ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                key: ValueKey(_favorite),
                color: CN.primary,
              ),
            ),
          ),
        if (widget.showOpenDetails && widget.historyId != null)
          IconButton(
            tooltip: tr('نمای کامل', '全体を見る'),
            onPressed: () => context.push('/translator/details/${widget.historyId}'),
            icon: Icon(Icons.open_in_full_rounded, color: CN.text),
          ),
      ],
    );
  }

  bool _hasNotices(TranslationResult r) =>
      r.qa.warningsFa.isNotEmpty || !r.qa.allChunksReturned || r.failedChunks > 0 || r.uncertainty.isNotEmpty || r.allNotes.isNotEmpty;

  Widget _notices(TranslationResult r) {
    final ratio = r.qa.lengthRatio;
    return CollapsibleSection(
      title: tr('نکات دقت و کنترل کیفیت', '正確さと品質のチェック'),
      subtitle: tr('عدم‌قطعیت‌ها و هشدارها، صادقانه', 'あいまいな点と注意を正直に'),
      accent: CN.accent,
      initiallyExpanded: r.qa.warningsFa.isNotEmpty || r.failedChunks > 0 || r.uncertainty.isNotEmpty,
      actions: [
        if (r.failedChunks > 0 || r.qa.warningsFa.isNotEmpty)
          Icon(
            Icons.warning_amber_rounded,
            color: CN.primary,
            size: 20,
          ).animate(onPlay: (c) => loopFew(c, reverse: true)).fade(begin: 1, end: 0.4, duration: 800.ms).isolated(),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (r.failedChunks > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: WarnNote(
                text: tr('${faDigits(r.failedChunks)} بخش از متن ترجمه نشد. این بخش‌ها حذف نشده‌اند و در «بند به بند» با علامت قرمز مشخص‌اند.', '${r.failedChunks} 部分が訳せませんでした。消してはいません。「段落ごと」に赤い印で出ています。'),
              ),
            ),
          if (!r.qa.allChunksReturned && r.failedChunks == 0)
            Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: WarnNote(text: tr('کنترل کیفیت: همه‌ی بخش‌ها کامل برنگشتند.', '品質チェック：一部がきちんと返ってきませんでした。')),
            ),
          for (final w in r.qa.warningsFa)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: WarnNote(text: w),
            ),
          if (ratio != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                tr('نسبت طول ترجمه به متن: ${faDigits(ratio.toStringAsFixed(2))}', '元の文に対する訳文の長さ：${ratio.toStringAsFixed(2)}'),
                style: TextStyle(fontSize: 12, color: CN.textFaint),
              ),
            ),
          for (final u in r.uncertainty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: CN.accent.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: CN.accent.withValues(alpha: 0.28)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.help_outline_rounded, color: CN.accent, size: 18),
                        const SizedBox(width: 6),
                        Text(
                          tr('عبارت مبهم: ', 'あいまいな言葉：'),
                          style: TextStyle(color: CN.accent, fontWeight: FontWeight.w700, fontSize: 13),
                        ),
                        Expanded(
                          child: Text(
                            u.span,
                            textDirection: TextDirection.ltr,
                            textAlign: TextAlign.right,
                            style: JaText.style(size: 15, weight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    for (final m in u.possibleMeaningsFa)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            m == u.chosen ? Icons.check_circle_rounded : Icons.circle_outlined,
                            size: 15,
                            color: m == u.chosen ? CN.accent : CN.textFaint,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(m, style: TextStyle(fontSize: 13.5, color: m == u.chosen ? CN.text : CN.textDim)),
                          ),
                        ],
                      ),
                    if (u.chosen != null && !u.possibleMeaningsFa.contains(u.chosen))
                      Text(tr('انتخاب‌شده: ${u.chosen}', '選んだもの：${u.chosen}'), style: const TextStyle(fontSize: 13.5)),
                    if (u.reasonFa != null) ...[
                      const SizedBox(height: 4),
                      Text(tr('چرا: ${u.reasonFa}', '理由：${u.reasonFa}'), style: TextStyle(fontSize: 12.5, color: CN.textDim)),
                    ],
                  ],
                ),
              ),
            ),
          if (r.allNotes.isNotEmpty) ...[
            const SizedBox(height: 2),
            GoldNote(title: tr('یادداشت‌های مترجم', '翻訳《ほんやく》者のメモ'), text: r.allNotes.map((n) => '• $n').join('\n')),
          ],
        ],
      ),
    );
  }

  Widget _pairTile(AlignedPair p) {
    final sentences = splitJapaneseSentences(p.japanese);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: CN.bg.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: p.failed ? CN.primary.withValues(alpha: 0.6) : CN.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                tr('بند ${faDigits(p.index + 1)}', '段落 ${p.index + 1}'),
                style: TextStyle(fontSize: 11.5, color: CN.textFaint, fontWeight: FontWeight.w700),
              ),
              const Spacer(),
              // DNA of this paragraph's Japanese (a picker inside when it has several sentences); the Persian has its own below
              if (p.japanese.trim().isNotEmpty) DnaButton(p.japanese, key: Key('pair-dna-ja-${p.index}'), size: 30),
              if (p.japanese.isNotEmpty) _RomajiCopy(japanese: p.japanese, compact: true),
              const SizedBox(width: 4),
              CopyButton(text: p.persian, label: tr('ترجمه‌ی بند', '段落の訳'), compact: true),
            ],
          ),
          const SizedBox(height: 6),
          if (p.failed) WarnNote(text: tr('این بخش پس از چند تلاش ترجمه نشد؛ متن اصلی‌اش در زیر حفظ شده است.', '何度か試しても、この部分は訳せませんでした。元の文は下に残してあります。')),
          for (final s in sentences)
            _SentenceTile(sentence: s, selected: _analysis.sentence == s, onTap: () => _pickSentence(s, p.japanese)),
          if (p.persian.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Divider(color: CN.line, height: 10),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: FaText(p.persian, size: 15.5)),
              DnaButton(p.persian, key: Key('pair-dna-fa-${p.index}'), size: 30),
            ]),
          ],
          if (p.literal != null && p.literal!.trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(tr('تحت‌اللفظی:', '直訳：'), style: TextStyle(fontSize: 11.5, color: CN.accent.withValues(alpha: 0.9))),
            FaText(p.literal!, size: 14, color: CN.textDim),
          ],
          if (p.notes.isNotEmpty) ...[const SizedBox(height: 6), GoldNote(text: p.notes.join('\n'))],
        ],
      ),
    );
  }

  Widget _wordSection(String japanese) {
    final a = _analysis;
    if (a.sentence == null) {
      final sentences = splitJapaneseSentences(japanese);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr('یک جمله را برای تحلیل انتخاب کنید:', '説明する文を一つ選んでください：'), style: TextStyle(color: CN.textDim, fontSize: 13)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final s in sentences.take(30))
                ActionChip(
                  label: Text(s.length > 24 ? '${s.substring(0, 24)}…' : s, style: JaText.style(size: 13)),
                  onPressed: () => _pickSentence(s, japanese),
                ),
            ],
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: CN.primary.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(12)),
          child: JaWithRomaji(a.sentence!, jaSize: 17, romajiSize: 14),
        ),
        const SizedBox(height: 8),
        // learning tools on this sentence: deep meaning, sentence DNA, tone lab, split translation, furigana
        SentenceLearnActions(sentence: a.sentence!, paragraph: japanese, fullText: widget.result.sourceText),
        const SizedBox(height: 10),
        if (a.loading) ...[
          const SkeletonCard(lines: 3),
          const SizedBox(height: 8),
          const SkeletonCard(lines: 2, title: false),
        ] else if (a.error != null)
          ErrorPanel(error: a.error!, onRetry: a.retry)
        else if (a.result != null)
          _WordTable(sentence: a.sentence!, result: a.result!, fromCache: a.fromCache, onRefresh: a.retry),
      ],
    );
  }

  Widget _altSection() {
    final a = _analysis;
    if (a.sentence == null) {
      return Text(tr('جایگزین‌ها پس از انتخاب یک جمله (بخش D یا E) نمایش داده می‌شوند.', '言いかえは、文を一つ選ぶと出てきます（D か E）。'), style: TextStyle(color: CN.textDim, fontSize: 13));
    }
    if (a.loading) return const Column(children: [SkeletonCard(lines: 3), SizedBox(height: 8), SkeletonCard(lines: 3)]);
    if (a.error != null) {
      return Text(tr('به‌دلیل خطا، جایگزین‌ها دریافت نشد (بخش E را ببینید).', 'エラーのため言いかえを取れませんでした（E を見てください）。'), style: TextStyle(color: CN.textDim));
    }
    final r = a.result;
    if (r == null) return const SizedBox.shrink();
    if (r.alternatives.isEmpty) return Text(tr('جایگزینی برگردانده نشد.', '言いかえは返ってきませんでした。'), style: TextStyle(color: CN.textDim));
    var i = 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (r.honorificsFa.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: GoldNote(
              title: tr('احترام و القاب', '敬語と呼び方'),
              text: r.honorificsFa.map((e) => '• $e').join('\n'),
              icon: Icons.workspace_premium_outlined,
            ),
          ),
        for (final alt in r.alternatives) _AltCard(alt: alt, best: alt.style == r.mostNaturalStyle).stagger(i++, stepMs: 50),
      ],
    );
  }
}

class _SentenceTile extends StatelessWidget {
  const _SentenceTile({required this.sentence, required this.selected, required this.onTap});
  final String sentence;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: CN.medium,
    margin: const EdgeInsets.symmetric(vertical: 3),
    decoration: BoxDecoration(
      color: selected ? CN.primary.withValues(alpha: 0.12) : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: selected ? CN.primary.withValues(alpha: 0.6) : Colors.transparent),
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [JaText(sentence, size: 17, selectable: false), RomajiText(sentence, size: 14, showLegend: false)],
        ),
      ),
    ),
  );
}

class _RomajiCopy extends StatelessWidget {
  const _RomajiCopy({required this.japanese, this.compact = true});
  final String japanese;
  final bool compact;
  @override
  Widget build(BuildContext context) => FutureBuilder<String>(
    future: fullRomaji(japanese),
    builder: (context, s) => CopyButton(text: s.data ?? '', label: tr('روماجی', 'ローマ字'), compact: compact),
  );
}

final _punct = RegExp(r'^[\s。、！？「」『』（）()・…〜～!?,.:;：；]+$');

String _normRomaji(String s) {
  var t = s.toLowerCase().replaceAll(RegExp(r"[\s'’\-\.]"), '');
  const mac = {'ā': 'a', 'ī': 'i', 'ū': 'u', 'ē': 'e', 'ō': 'o', 'â': 'a', 'î': 'i', 'û': 'u', 'ê': 'e', 'ô': 'o'};
  mac.forEach((k, v) => t = t.replaceAll(k, v));
  for (final p in ['ou', 'oo', 'uu', 'aa', 'ii', 'ee']) {
    t = t.replaceAll(p, p[0]);
  }
  return t;
}

/// Model words aligned with on-device tokens. The on-device romaji is authoritative.
class _WordTable extends StatefulWidget {
  const _WordTable({required this.sentence, required this.result, required this.fromCache, required this.onRefresh});
  final String sentence;
  final AnalysisResult result;
  final bool fromCache;
  final VoidCallback onRefresh;
  @override
  State<_WordTable> createState() => _WordTableState();
}

class _WordTableState extends State<_WordTable> {
  bool _table = false;
  late Future<List<_WordRomaji>> _aligned = _align();

  @override
  void didUpdateWidget(covariant _WordTable old) {
    super.didUpdateWidget(old);
    if (old.result != widget.result) _aligned = _align();
  }

  Future<List<_WordRomaji>> _align() async {
    final whole = await RomajiMemo.of(widget.sentence);
    final tokens = whole.tokens;
    var ti = 0;
    final out = <_WordRomaji>[];
    for (final w in widget.result.words) {
      String? engine;
      var uncertain = false;
      // Skip whitespace / punctuation tokens the model does not list as words.
      while (ti < tokens.length &&
          (tokens[ti].surface.trim().isEmpty || (_punct.hasMatch(tokens[ti].surface) && !w.surface.startsWith(tokens[ti].surface)))) {
        ti++;
      }
      // Try to consume tokens whose surfaces concatenate to this word.
      final start = ti;
      final buf = StringBuffer();
      final parts = <RomajiToken>[];
      while (ti < tokens.length && buf.length < w.surface.length) {
        buf.write(tokens[ti].surface);
        parts.add(tokens[ti]);
        ti++;
      }
      if (buf.toString() == w.surface && parts.isNotEmpty) {
        engine = parts.map((p) => p.romaji).join(' ');
        uncertain = parts.any((p) => p.uncertain);
      } else {
        ti = start; // misaligned: convert the word alone (context-free fallback)
        final alone = await RomajiMemo.of(w.surface);
        engine = alone.romaji;
        uncertain = alone.hasUncertain;
      }
      final model = w.romaji;
      final agree = model == null || model.isEmpty || uncertain ? null : _normRomaji(model) == _normRomaji(engine);
      out.add(_WordRomaji(engine: engine, uncertain: uncertain, model: model, agree: agree));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final words = widget.result.words;
    return FutureBuilder<List<_WordRomaji>>(
      future: _aligned,
      builder: (context, snap) {
        final rom = snap.data;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (widget.fromCache) TagChip(tr('از حافظه‌ی دستگاه', '端末《たんまつ》の記録から'), icon: Icons.offline_bolt_outlined, color: CN.accent),
                const Spacer(),
                SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(value: false, icon: Icon(Icons.view_agenda_outlined, size: 16), label: Text(tr('کارت', 'カード'))),
                    ButtonSegment(value: true, icon: Icon(Icons.table_rows_outlined, size: 16), label: Text(tr('جدول', '表'))),
                  ],
                  selected: {_table},
                  onSelectionChanged: (s) {
                    Haptics.tap();
                    setState(() => _table = s.first);
                  },
                ),
                IconButton(
                  tooltip: tr('تحلیل دوباره', 'もう一度説明する'),
                  onPressed: widget.onRefresh,
                  icon: Icon(Icons.refresh_rounded, color: CN.textDim),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (words.isEmpty) Text(tr('واژه‌ای برنگشت.', '単語が返ってきませんでした。'), style: TextStyle(color: CN.textDim)),
            AnimatedSwitcher(
              duration: CN.medium,
              child: _table
                  ? _tableView(words, rom)
                  : Column(
                      key: const ValueKey('cards'),
                      children: [
                        for (var i = 0; i < words.length; i++)
                          _WordCard(w: words[i], r: rom != null && i < rom.length ? rom[i] : null).stagger(i, stepMs: 40),
                      ],
                    ),
            ),
            if (widget.result.uncertaintyFa.isNotEmpty) ...[
              const SizedBox(height: 8),
              GoldNote(title: tr('نکات عدم‌قطعیت', 'はっきりしない点'), text: widget.result.uncertaintyFa.map((e) => '• $e').join('\n'), icon: Icons.help_outline),
            ],
            const SizedBox(height: 6),
            RubyLabel(
              tr('روماجی با تحلیلگر روی دستگاه محاسبه می‌شود؛ پیشنهاد مدل فقط وقتی با آن یکی نیست، جداگانه نشان داده می‌شود.', 'ローマ字は端末《たんまつ》の解析《かいせき》で計算します。モデルの案は、それと違《ちが》うときだけ別に出します。'),
              style: TextStyle(fontSize: 11, color: CN.textFaint),
            ),
          ],
        );
      },
    );
  }

  Widget _tableView(List<WordAnalysis> words, List<_WordRomaji>? rom) {
    TextStyle h = TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: CN.primaryText);
    return SingleChildScrollView(
      key: const ValueKey('table'),
      scrollDirection: Axis.horizontal,
      child: DataTable(
        headingRowHeight: 36,
        dataRowMinHeight: 44,
        dataRowMaxHeight: 96,
        columnSpacing: 18,
        columns: [
          DataColumn(label: Text(tr('واژه', '単語'), style: h)),
          DataColumn(label: Text(tr('خوانش', '読み'), style: h)),
          DataColumn(label: Text(tr('روماجی', 'ローマ字'), style: h)),
          DataColumn(label: Text(tr('معنی', '意味'), style: h)),
          DataColumn(label: Text(tr('نقش دستوری', '品詞'), style: h)),
          DataColumn(label: Text(tr('ساخت', '形'), style: h)),
          DataColumn(label: Text(tr('کاربرد', '使い方'), style: h)),
          DataColumn(label: Text(tr('رسمیت', 'ていねいさ'), style: h)),
        ],
        rows: [
          for (var i = 0; i < words.length; i++)
            DataRow(
              cells: [
                DataCell(Text(words[i].surface, style: JaText.style(size: 16, weight: FontWeight.w700))),
                DataCell(Text(words[i].readingKana ?? '—', style: JaText.style(size: 13))),
                DataCell(_RomajiCell(r: rom != null && i < rom.length ? rom[i] : null)),
                DataCell(ConstrainedBox(constraints: const BoxConstraints(maxWidth: 180), child: Text(words[i].meaningFa ?? '—'))),
                DataCell(ConstrainedBox(constraints: const BoxConstraints(maxWidth: 160), child: Text(words[i].grammarRoleFa ?? '—'))),
                DataCell(ConstrainedBox(constraints: const BoxConstraints(maxWidth: 160), child: Text(words[i].formationFa ?? '—'))),
                DataCell(ConstrainedBox(constraints: const BoxConstraints(maxWidth: 180), child: Text(words[i].usageFa ?? '—'))),
                DataCell(Text(words[i].formality ?? '—')),
              ],
            ),
        ],
      ),
    );
  }
}

class _WordRomaji {
  _WordRomaji({required this.engine, required this.uncertain, this.model, this.agree});
  final String engine;
  final bool uncertain;
  final String? model;
  final bool? agree; // null = cannot compare
}

class _RomajiCell extends StatelessWidget {
  const _RomajiCell({this.r});
  final _WordRomaji? r;
  @override
  Widget build(BuildContext context) {
    final w = r;
    if (w == null) return const SizedBox(width: 40, child: Skeleton(height: 10));
    final base = RomajiText.style(14);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          w.uncertain ? (w.model ?? '?') : w.engine,
          textDirection: TextDirection.ltr,
          style: w.uncertain
              ? base.copyWith(color: CN.primary, decoration: TextDecoration.underline, decorationStyle: TextDecorationStyle.dotted)
              : base,
        ),
        if (w.uncertain)
          Text(w.model != null ? tr('پیشنهاد مدل، تأییدنشده', 'モデルの案（未確認）') : tr('خوانش نامشخص', '読みが不明'), style: TextStyle(fontSize: 10, color: CN.primaryText))
        else if (w.agree == false)
          Text(
            tr('مدل: ${w.model}', 'モデル：${w.model}'),
            textDirection: TextDirection.ltr,
            style: TextStyle(fontSize: 10.5, color: CN.accent),
          ),
      ],
    );
  }
}

class _WordCard extends StatelessWidget {
  const _WordCard({required this.w, this.r});
  final WordAnalysis w;
  final _WordRomaji? r;

  @override
  Widget build(BuildContext context) {
    Widget row(String k, String? v) => v == null || v.trim().isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 3),
            child: RichText(
              text: TextSpan(
                style: TextStyle(fontFamily: CN.faFont, fontFamilyFallback: const [CN.jaFont], fontSize: 13.5, color: CN.text, height: 1.7),
                children: [
                  TextSpan(
                    text: '$k: ',
                    style: TextStyle(color: CN.textFaint, fontWeight: FontWeight.w600),
                  ),
                  TextSpan(text: v),
                ],
              ),
            ),
          );
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: CN.bg.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: CN.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Directionality(
            textDirection: TextDirection.ltr,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(w.surface, style: JaText.style(size: 22, weight: FontWeight.w700)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (w.readingKana != null) Text(w.readingKana!, style: JaText.style(size: 13, color: CN.textDim)),
                      _RomajiCell(r: r),
                    ],
                  ),
                ),
                if (w.formality != null) TagChip(w.formality!, color: CN.accent),
                // flashcard (SM-2); the reading on the card is computed on the device, not taken from here
                if ((w.meaningFa ?? '').trim().isNotEmpty)
                  FlashcardToggle(lang: 'ja', front: w.surface, meaning: w.meaningFa!, source: 'analysis'),
              ],
            ),
          ),
          if (w.lemma != null && w.lemma != w.surface)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                children: [
                  Text(tr('ریشه: ', '元の形：'), style: TextStyle(fontSize: 12.5, color: CN.textFaint)),
                  Text(w.lemma!, style: JaText.style(size: 13)),
                ],
              ),
            ),
          row(tr('معنی', '意味'), w.meaningFa),
          row(tr('نقش دستوری', '品詞'), w.grammarRoleFa),
          row(tr('ساخت', '形'), w.formationFa),
          row(tr('کاربرد', '使い方'), w.usageFa),
        ],
      ),
    );
  }
}

class _AltCard extends StatelessWidget {
  const _AltCard({required this.alt, required this.best});
  final AlternativeExpression alt;
  final bool best;
  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: CN.bg.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: best ? CN.accent.withValues(alpha: 0.7) : CN.line, width: best ? 1.4 : 1),
        boxShadow: best ? [BoxShadow(color: CN.accent.withValues(alpha: 0.12), blurRadius: 16)] : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              TagChip(alt.styleLabel, color: best ? CN.accent : CN.primary),
              if (best) ...[const SizedBox(width: 6), TagChip(tr('طبیعی‌ترین', 'いちばん自然'), icon: Icons.star_rounded, color: CN.accent)],
              const Spacer(),
              if (alt.frequency != null) Text(alt.frequencyLabel, style: TextStyle(fontSize: 11.5, color: CN.textDim)),
              const SizedBox(width: 6),
              CopyButton(text: alt.japanese, label: tr('ژاپنی', '日本語'), compact: true),
            ],
          ),
          const SizedBox(height: 8),
          JaWithRomaji(alt.japanese, jaSize: 17, romajiSize: 14),
          if (alt.persian != null) ...[const SizedBox(height: 4), FaText(alt.persian!, size: 14.5)],
          if (alt.differenceFa != null) Text(alt.differenceFa!, style: TextStyle(fontSize: 12.5, color: CN.textDim, height: 1.7)),
        ],
      ),
    );
  }
}
