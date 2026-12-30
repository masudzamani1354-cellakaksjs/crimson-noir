// Shared pieces of the new Academy sections: example lines with audio + karaoke, «جدید» badges, section headers,
// multiple-choice questions, search fields. Theme colours only (CN.*), so every palette and light/dark works.
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/widgets/bidi_text.dart';
import '../../core/mode/app_side.dart';
import '../../audio/widgets/speak.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import '../../core/widgets/ruby_label.dart';
import '../study/dna_sheet.dart' show DnaButton;

/// One example: Japanese with karaoke romaji (exact, from the pack's tokens), Persian, speaker button.
class LearnExample extends StatelessWidget {
  const LearnExample(this.e, {super.key, this.jaSize = 18});
  final Map<String, dynamic> e;
  final double jaSize;
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        decoration: BoxDecoration(color: CN.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: CN.line)),
        child: KaraokeBlock(
          japanese: e['ja'] as String,
          persian: e['fa'] as String?,
          tokens: e['tok'] == null ? null : tokensFromJson(e['tok'] as List),
          jaSize: jaSize,
          // Sentence DNA of the line in the language this side learns (Japanese on the Persian side, Persian on the
          // Japanese side when the example has it)
          trailing: DnaButton(
            AppSideController.I.value == AppSide.ja && (e['fa'] as String? ?? '').trim().isNotEmpty ? rubyBase(e['fa'] as String) : rubyBase(e['ja'] as String),
            key: const Key('example-dna'),
          ),
        ),
      );
}

/// «جدید» (fa) / «新» (ja) badge with the entry's date, for entries that came with a server update.
class NewBadge extends StatelessWidget {
  const NewBadge({super.key, required this.item, this.ja = false});
  final Map<String, dynamic> item;
  final bool ja;
  static bool isNew(Map item) => item['_new'] == true;
  @override
  Widget build(BuildContext context) {
    if (!isNew(item)) return const SizedBox.shrink();
    final d = item['updated'] as String? ?? '';
    return Container(
      margin: const EdgeInsetsDirectional.only(start: 6),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(color: CN.accent, borderRadius: BorderRadius.circular(8)),
      // the date reads left to right inside the Persian badge (2026-12-29 drew as ۲۹-۱۲-۲۰۲۶)
      child: Text(ja ? '新 $d' : 'جدید \u2066${faDigits(d)}\u2069', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: CN.onAccent)),
    ).animate(onPlay: (c) => loopFew(c, reverse: true, restAtEnd: true)).fade(begin: 0.65, end: 1, duration: 1200.ms).isolated();
  }
}

/// Big animated glyph header card used at the top of each section.
class LearnHeader extends StatelessWidget {
  const LearnHeader({super.key, required this.glyph, required this.title, required this.text, this.jaGlyph = true});
  final String glyph, title, text;
  final bool jaGlyph;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: CN.card(glow: CN.primary),
        child: Row(children: [
          Text(glyph, style: jaGlyph ? JaText.style(size: 42, weight: FontWeight.w700, color: CN.primary) : TextStyle(fontSize: 40, fontWeight: FontWeight.w800, color: CN.primary))
              .animate(onPlay: (c) => loopFew(c, reverse: true))
              .scaleXY(begin: 0.96, end: 1.04, duration: 1600.ms, curve: Curves.easeInOut).isolated(),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: CN.accentText)),
              const SizedBox(height: 4),
              Text(text, style: TextStyle(fontSize: 13, color: CN.textDim, height: 1.5)),
            ]),
          ),
        ]),
      );
}

/// A tappable list card (title, subtitle, optional leading glyph, badge).
class LearnTile extends StatelessWidget {
  const LearnTile({super.key, required this.title, this.subtitle, this.glyph, this.onTap, this.badge, this.trailing, this.jaTitle = false});
  final String title;
  final String? subtitle, glyph;
  final VoidCallback? onTap;
  final Widget? badge, trailing;
  final bool jaTitle;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: PressableCard(
          onTap: onTap,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(children: [
            if (glyph != null) ...[
              Container(
                constraints: const BoxConstraints(minWidth: 52),
                height: 52,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: CN.primary.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(14), border: Border.all(color: CN.primary.withValues(alpha: 0.3))),
                child: Text(glyph!, style: JaText.style(size: glyph!.characters.length > 2 ? 16 : 24, weight: FontWeight.w700, color: CN.primaryText)),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Flexible(child: Text(title, style: jaTitle ? JaText.style(size: 16, weight: FontWeight.w700) : const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800))),
                  ?badge,
                ]),
                if (subtitle != null) ...[
                  const SizedBox(height: 3),
                  Text(subtitle!, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: CN.textDim)),
                ],
              ]),
            ),
            trailing ?? Icon(forwardChevron, color: CN.textDim),
          ]),
        ),
      );
}

/// Multiple-choice question with immediate feedback (theme colours). [onAnswer] gets whether it was right.
class McqCard extends StatefulWidget {
  const McqCard({super.key, required this.question, required this.options, required this.answer, this.explain, this.onAnswer, this.jaOptions = true, this.header, this.locked, this.rtlOptions = false});
  final String question;
  final List<String> options;
  final int answer;
  final String? explain;
  final ValueChanged<bool>? onAnswer;
  final bool jaOptions;
  final Widget? header;

  /// Persian options (right to left, Persian font first).
  final bool rtlOptions;

  /// Controlled mode (exams): the picked index from outside; null = not answered.
  final int? locked;
  @override
  State<McqCard> createState() => _McqCardState();
}

class _McqCardState extends State<McqCard> {
  int? _picked;
  @override
  void didUpdateWidget(McqCard old) {
    super.didUpdateWidget(old);
    if (old.question != widget.question) _picked = null;
  }

  @override
  Widget build(BuildContext context) {
    final picked = widget.locked ?? _picked;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: CN.card(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (widget.header != null) widget.header!,
        if (widget.question.isNotEmpty)
          Text(widget.question, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: CN.text, fontFamily: CN.faFont, fontFamilyFallback: const [CN.jaFont], height: 1.5)),
        const SizedBox(height: 8),
        for (final (i, o) in widget.options.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: OutlinedButton(
              key: ValueKey('mcq-$i'),
              style: OutlinedButton.styleFrom(
                alignment: AlignmentDirectional.centerStart,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                backgroundColor: picked == null
                    ? null
                    : i == widget.answer
                        ? CN.success.withValues(alpha: 0.14)
                        : (picked == i ? CN.error.withValues(alpha: 0.12) : null),
                side: BorderSide(
                  width: 1.4,
                  color: picked == null ? CN.line : (i == widget.answer ? CN.success : (picked == i ? CN.error : CN.line)),
                ),
              ),
              onPressed: picked != null
                  ? null
                  : () {
                      setState(() => _picked = i);
                      widget.onAnswer?.call(i == widget.answer);
                    },
              child: widget.rtlOptions
                  ? Directionality(
                      textDirection: TextDirection.rtl,
                      child: SizedBox(width: double.infinity, child: _RtlOption(o)),
                    )
                  : widget.jaOptions
                      ? RubyLabel(o, style: JaText.style(size: 16, color: CN.text).copyWith(height: 1.5)) // Japanese may carry readings ruby markup
                      : Text(o, style: TextStyle(fontSize: 15, color: CN.text)),
            ),
          ),
        if (picked != null && widget.explain != null && widget.explain!.isNotEmpty)
          GoldNote(text: widget.explain!).animate().fadeIn(duration: 250.ms).slideY(begin: 0.1, end: 0),
      ]),
    );
  }
}

/// A Persian option of [McqCard]: each line takes its own direction, so a Finglish line under the Persian one
/// («باشه، مرسی!» / «bāshe, mersi!») keeps its «!» at the end instead of jumping to the front.
class _RtlOption extends StatelessWidget {
  const _RtlOption(this.text);
  final String text;
  @override
  Widget build(BuildContext context) {
    final st = TextStyle(fontFamily: CN.faFont, fontFamilyFallback: const [CN.jaFont], fontSize: 16.5, fontWeight: FontWeight.w600, color: CN.text, height: 1.5);
    final lines = text.split('\n');
    if (lines.length == 1 && textDirOf(text) == TextDirection.rtl) return BidiText(text, style: st);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      for (final l in lines)
        textDirOf(l) == TextDirection.rtl
            ? BidiText(l, style: st)
            : RomanText(l, key: const Key('mcq-roman'), textAlign: TextAlign.right, style: st.copyWith(fontSize: 13.5, fontWeight: FontWeight.w700, color: CN.accentText)),
    ]);
  }
}

/// Search box used by the long lists.
class LearnSearch extends StatelessWidget {
  const LearnSearch({super.key, required this.onChanged, this.hint = 'جستجو…'});
  final ValueChanged<String> onChanged;
  final String hint;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          onChanged: onChanged,
          decoration: InputDecoration(prefixIcon: const Icon(Icons.search_rounded), hintText: hint, isDense: true),
        ),
      );
}

/// Waits for a pack, shows the loader, then builds. Reloads when a server update was merged.
class PackBuilder extends StatelessWidget {
  const PackBuilder({super.key, required this.load, required this.builder, required this.revision});
  final Future<Map<String, dynamic>> Function() load;
  final Widget Function(BuildContext, Map<String, dynamic>) builder;
  final ValueNotifier<int> revision;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
        valueListenable: revision,
        builder: (context, _, _) => FutureBuilder<Map<String, dynamic>>(
          future: load(),
          builder: (context, snap) {
            if (snap.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('بارگذاری نشد: ${snap.error}')));
            if (!snap.hasData) return const Center(child: CNLoader(size: 22));
            return builder(context, snap.data!);
          },
        ),
      );
}

List<Map<String, dynamic>> maps(Object? l) => [for (final m in (l as List? ?? const [])) if (m is Map) m.cast<String, dynamic>()];

/// The pack's sources (title + address), selectable and copyable; [ja] for the Japanese-speaker side.
class SourcesCard extends StatelessWidget {
  const SourcesCard({super.key, required this.sources, this.ja = false});
  final List<Map<String, dynamic>> sources;
  final bool ja;
  @override
  Widget build(BuildContext context) {
    if (sources.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(top: 12, bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: CN.card(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(Icons.menu_book_rounded, size: 18, color: CN.accent),
          const SizedBox(width: 6),
          Text(ja ? '出典' : 'منبع‌ها', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: CN.accentText)),
        ]),
        for (final s in sources)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(s['title'] as String? ?? '', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: CN.text)),
                  if ((s['url'] as String? ?? '').isNotEmpty)
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: SelectableText(s['url'] as String, style: TextStyle(fontSize: 11.5, color: CN.textDim)),
                    ),
                ]),
              ),
              if ((s['url'] as String? ?? '').isNotEmpty) CopyButton(text: s['url'] as String, label: ja ? 'コピー' : 'کپی', compact: true),
            ]),
          ),
      ]),
    );
  }
}

/// Links to sections that live elsewhere (e.g. the slang branch's «ضرب‌المثل» /proverbs and «کنایه» /kinaye):
/// one button per feature id that is registered for the current side; nothing when none is (no duplicate content
/// here, only the way there).
class RelatedSideLinks extends StatelessWidget {
  const RelatedSideLinks({super.key, required this.ids});
  final List<String> ids;
  @override
  Widget build(BuildContext context) {
    final side = AppSide.of(context);
    final fs = [for (final id in ids) ?SideFeatures.byId(id)].where((f) => f.on(side)).toList();
    if (fs.isEmpty) return const SizedBox.shrink();
    final ja = side == AppSide.ja;
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(ja ? 'あわせて読む' : 'ادامه در بخش‌های دیگر', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: CN.accentText)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final f in fs)
            ActionChip(
              key: Key('related-${f.id}'),
              avatar: Icon(f.icon ?? Icons.arrow_outward_rounded, size: 18, color: CN.accent),
              label: RubyLabel(f.title(side), style: ja ? JaText.style(size: 13.5, weight: FontWeight.w700) : const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
              onPressed: () => f.push ? context.push(f.route) : context.go(f.route),
            ),
        ]),
      ]),
    );
  }
}
